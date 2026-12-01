import Foundation
import ImageIO

/// Sony a6700 "PC Remote" client over PTP/IP.
///
/// Flow: iPad joins the camera's Wi-Fi Direct network → this client connects to the camera
/// (TCP 15740), opens a PTP session and does the Sony SDIO handshake → when the photographer
/// presses the camera's own shutter, the camera queues the shot (object 0xFFFFC001) and raises an
/// event / bumps property 0xD215 → we download it with GetObjectInfo + GetObject and publish it.
final class CameraLink {
    static let shared = CameraLink()

    enum State: Equatable {
        case stopped
        case browsingCard
        case searching
        case connecting(String)
        case connected(model: String, host: String)
        case failed(String)
    }

    private(set) var state: State = .stopped
    private(set) var receivedCount = 0
    private(set) var logLines: [String] = []

    /// Overridable for tests.
    lazy var outputDir: URL = PhotoStore.shared.cameraDir
    var requireWiFi = true
    var hostProvider: () -> [String] = CameraLink.defaultHosts
    var onPhoto: ((URL) -> Void)? = { url in
        NotificationCenter.default.post(name: .photosChanged, object: nil)
        NotificationCenter.default.post(name: .newCameraPhoto, object: url)
    }

    /// Called (main queue) when no camera answered, e.g. the phone is not on the camera's Wi-Fi.
    var onCameraUnreachable: (() -> Void)? = { WifiJoiner.recoverCamera() }

    private let lock = NSLock()
    private var running = false
    private var generation = 0
    private var cmd: BlockingSocket?
    private var evt: BlockingSocket?
    private var tid: UInt32 = 0
    private let eventSem = DispatchSemaphore(value: 0)
    /// One session at a time: a restarted worker waits until the previous one has fully exited,
    /// so a stale worker can never close or reuse the new session's sockets.
    private let workQueue = DispatchQueue(label: "ptpip.worker", qos: .userInitiated)
    private var eventChannelDead = false
    private var propsSupported = true

    private static let port: UInt16 = 15740

    private var guid: Data {
        let key = "ptpipGUID"
        if let d = UserDefaults.standard.data(forKey: key), d.count == 16 { return d }
        var u = UUID().uuid
        let d = Data(bytes: &u, count: 16)
        UserDefaults.standard.set(d, forKey: key)
        return d
    }

    static func defaultHosts() -> [String] {
        var hosts: [String] = []
        let manual = AppSettings.shared.cameraHost.trimmingCharacters(in: .whitespaces)
        if !manual.isEmpty { hosts.append(manual) }
        // On the camera's Wi-Fi Direct network the camera is the DHCP server / gateway (x.y.z.1).
        if let ip = NetUtil.wifiAddress() {
            let p = ip.split(separator: ".")
            if p.count == 4 { hosts.append("\(p[0]).\(p[1]).\(p[2]).1") }
        }
        hosts.append("192.168.122.1")   // Sony's usual Wi-Fi Direct address
        var seen = Set<String>()
        return hosts.filter { seen.insert($0).inserted }
    }

    // MARK: lifecycle

    func start() {
        lock.lock()
        if running { lock.unlock(); return }
        running = true
        generation += 1
        let gen = generation
        lock.unlock()
        workQueue.async { [weak self] in self?.run(gen) }
    }

    /// Uses the same PTP worker as foreground intake. The caller owns the iOS time budget.
    func startLockedDiagnostic(host: String, report: @escaping (String) -> Void, completion: @escaping () -> Void) -> Bool {
        lock.lock()
        guard !running else { lock.unlock(); return false }
        running = true
        generation += 1
        let gen = generation
        lock.unlock()
        workQueue.async {
            defer {
                self.teardown()
                self.lock.lock()
                if self.generation == gen { self.running = false }
                self.lock.unlock()
                DispatchQueue.main.async(execute: completion)
            }
            guard self.alive(gen) else { return }
            do { _ = try self.session(gen, diagnosticHost: host, diagnostic: report) }
            catch {
                if self.alive(gen) { report("PTP denemesi başarısız: \(error)") }
            }
        }
        return true
    }

    func stop() {
        lock.lock()
        running = false
        generation += 1
        let sockets = [cmd, evt]
        cardSession = nil
        let pending = cardJobs
        cardJobs.removeAll()
        lock.unlock()
        pending.forEach { $0.cancel() }
        sockets.forEach { $0?.close() }     // unblocks the worker; it clears its own references
        eventSem.signal()
        setState(.stopped)
    }

    private func alive(_ gen: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return running && gen == generation
    }

    private func run(_ gen: Int) {
        while alive(gen) {
            do {
                _ = try session(gen)
            } catch {
                if alive(gen) {
                    log("Hata: \(error)")
                    setState(.failed("\(error)"))
                    if case PTPError.notFound = error {
                        DispatchQueue.main.async {
                            if self.alive(gen) { self.onCameraUnreachable?() }
                        }
                    }
                }
            }
            teardown()
            // retry until stopped (camera off, Wi-Fi lost, screen unlocked …)
            for _ in 0..<20 where alive(gen) { Thread.sleep(forTimeInterval: 0.1) }
        }
    }

    struct CardPhoto {
        let handle: UInt32
        let info: PTPObjectInfo
    }

    private struct CardJob {
        let run: () throws -> Void
        let cancel: () -> Void
    }

    private var cardSession: UUID?
    private var cardJobs: [CardJob] = []

    // Main queue. The existing worker drains its socket before the contents session opens.
    func openCard(completion: @escaping (Result<[UInt32], Error>) -> Void) -> UUID? {
        guard case .connected(_, let host) = state else { return nil }
        stop()
        let id = UUID()
        lock.lock()
        running = true
        generation += 1
        let gen = generation
        cardSession = id
        lock.unlock()
        setState(.browsingCard)
        workQueue.async {
            defer {
                self.teardown()
                self.clearCardSession(id)
            }
            var listed = false
            do {
                guard self.alive(gen) else { throw PTPError.closed }
                let handles = try self.session(gen, diagnosticHost: host, card: true)
                listed = true
                DispatchQueue.main.async { completion(.success(handles)) }
                var keepAlive = Date()
                while self.alive(gen) {
                    _ = self.eventSem.wait(timeout: .now() + 0.5)
                    if !self.alive(gen) { break }
                    if self.eventSocketFailed() { throw PTPError.closed }
                    if let job = self.takeCardJob(id) {
                        try job.run()
                        keepAlive = Date()
                    } else if Date().timeIntervalSince(keepAlive) >= 8 {
                        _ = try self.transact(PTPCode.getDeviceInfo, [])
                        keepAlive = Date()
                    }
                }
            } catch {
                if !listed { DispatchQueue.main.async { completion(.failure(error)) } }
                if self.alive(gen) { self.log("Kamera kartı: \(error)") }
            }
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .cameraCardClosed, object: id)
            }
        }
        return id
    }

    func closeCard(_ id: UUID) {
        lock.lock()
        let matches = cardSession == id
        lock.unlock()
        if matches { stop() }
    }

    private func clearCardSession(_ id: UUID) {
        lock.lock()
        guard cardSession == id else { lock.unlock(); return }
        cardSession = nil
        running = false
        let endingGeneration = generation
        let pending = cardJobs
        cardJobs.removeAll()
        lock.unlock()
        pending.forEach { $0.cancel() }
        setState(.stopped, generation: endingGeneration)
    }

    private func takeCardJob(_ id: UUID) -> CardJob? {
        lock.lock(); defer { lock.unlock() }
        return cardSession == id && !cardJobs.isEmpty ? cardJobs.removeFirst() : nil
    }

    private func enqueueCard<Value>(_ id: UUID, operation: @escaping () throws -> Value,
                                    completion: @escaping (Result<Value, Error>) -> Void) {
        let finish: (Result<Value, Error>) -> Void = { result in
            DispatchQueue.main.async { completion(result) }
        }
        let job = CardJob(run: {
            do { finish(.success(try operation())) }
            catch {
                finish(.failure(error))
                // A camera response leaves the command channel synchronized.
                if case PTPError.response = error { return }
                if case PTPError.protocolError = error { return }
                throw error
            }
        }, cancel: { finish(.failure(PTPError.closed)) })
        lock.lock()
        guard cardSession == id else { lock.unlock(); job.cancel(); return }
        cardJobs.append(job)
        lock.unlock()
        eventSem.signal()
    }

    func cardPhoto(_ id: UUID, handle: UInt32, completion: @escaping (Result<CardPhoto?, Error>) -> Void) {
        enqueueCard(id, operation: {
            let reply = try self.transact(PTPCode.getObjectInfo, [handle])
            if reply.code == 0x2009 { return nil } // object no longer exists
            guard reply.code == PTPCode.ok else { throw PTPError.response(reply.code, "Fotoğraf bilgisi") }
            let info = try PTPObjectInfo.parse(reply.data)
            guard info.size > 0, self.isCardJPEG(info) else { return nil }
            return CardPhoto(handle: handle, info: info)
        }, completion: completion)
    }

    private func isCardJPEG(_ info: PTPObjectInfo) -> Bool {
        info.format == PTPCode.formatJPEG ||
            ["jpg", "jpeg"].contains((info.filename as NSString).pathExtension.lowercased())
    }

    private func readCardThumbnail(_ handle: UInt32) throws -> Data? {
        var data = Data()
        let limit = 512 * 1024
        var overflow = false
        let reply = try transact(PTPCode.getThumb, [handle]) { chunk in
            guard !overflow else { return }
            guard chunk.count <= limit - data.count else {
                overflow = true
                data.removeAll()
                return
            }
            data.append(chunk)
        }
        return reply.code == PTPCode.ok && !data.isEmpty && !overflow ? data : nil
    }

    func cardPreview(_ id: UUID, photo: CardPhoto, maxPixelSize: Int,
                     completion: @escaping (Result<CGImage, Error>) -> Void) {
        enqueueCard(id, operation: {
            try autoreleasepool {
                try self.readCardPreview(photo, maxPixelSize: maxPixelSize)
            }
        }, completion: completion)
    }

    private func readCardPreview(_ photo: CardPhoto, maxPixelSize: Int) throws -> CGImage {
        let openOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        func thumbnail(from source: CGImageSource) -> CGImage? {
            CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
        }

        let cameraThumbnail = try readCardThumbnail(photo.handle)
            .flatMap { CGImageSourceCreateWithData($0 as CFData, openOptions) }
            .flatMap(thumbnail)
        let usableSize = maxPixelSize <= 160 ? 96 : 480
        if let image = cameraThumbnail, max(image.width, image.height) >= usableSize { return image }

        // Use a small, bounded on-disk copy when the camera thumbnail is missing or
        // too small. ImageIO decodes only a scaled image; nothing is added to Gallery.
        let limit: UInt64 = 48 * 1024 * 1024
        guard UInt64(photo.info.size) <= limit else {
            if let image = cameraThumbnail { return image }
            throw PTPError.protocolError("önizleme için JPEG çok büyük")
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        let fm = FileManager.default
        guard fm.createFile(atPath: file.path, contents: nil) else {
            throw PTPError.protocolError("geçici önizleme dosyası oluşturulamadı")
        }
        defer { try? fm.removeItem(at: file) }
        guard let output = try? FileHandle(forWritingTo: file) else {
            throw PTPError.protocolError("önizleme dosyası açılamadı")
        }
        defer { output.closeFile() }
        var written: UInt64 = 0
        var overflow = false
        let reply = try transact(PTPCode.getObject, [photo.handle], timeout: 15) { chunk in
            guard !overflow else { return }
            guard UInt64(chunk.count) <= limit - written else { overflow = true; return }
            output.write(chunk)
            written += UInt64(chunk.count)
        }
        if reply.code == PTPCode.ok, !overflow, written == UInt64(photo.info.size),
           let source = CGImageSourceCreateWithURL(file as CFURL, openOptions),
           let image = thumbnail(from: source) { return image }
        if let image = cameraThumbnail { return image }
        if reply.code != PTPCode.ok { throw PTPError.response(reply.code, "Fotoğraf önizlemesi") }
        throw PTPError.protocolError("JPEG önizlemesi oluşturulamadı")
    }

    func downloadCardPhoto(_ id: UUID, photo: CardPhoto, completion: @escaping (Result<Bool, Error>) -> Void) {
        enqueueCard(id, operation: {
            // Handles can change after card removal. Recheck the original before writing it.
            let reply = try self.transact(PTPCode.getObjectInfo, [photo.handle])
            guard reply.code == PTPCode.ok else { throw PTPError.response(reply.code, "Fotoğraf bilgisi") }
            let info = try PTPObjectInfo.parse(reply.data)
            guard self.isCardJPEG(info), info.filename == photo.info.filename,
                  info.size == photo.info.size else { throw PTPError.protocolError("kart içeriği değişti, listeyi yenileyin") }
            let result = try self.download(info, handle: photo.handle, skipIfKnown: false, diagnostic: nil)
            if result == .discarded { throw PTPError.protocolError("fotoğraf eksiksiz kaydedilemedi") }
            return result == .saved
        }, completion: completion)
    }

    private func cardHandles(_ gen: Int) throws -> [UInt32] {
        for enabled: UInt32 in [0, 1] {
            let reply = try transact(PTPCode.sonyContentsTransferMode, [2, enabled, 0])
            guard reply.code == PTPCode.ok else { throw PTPError.response(reply.code, "Sony kart aktarım modu") }
        }
        var storage = try transact(PTPCode.getStorageIDs, [])
        for _ in 0..<8 where storage.code == PTPCode.storeNotAvailable && alive(gen) {
            Thread.sleep(forTimeInterval: 0.5)
            storage = try transact(PTPCode.getStorageIDs, [])
        }
        guard storage.code == PTPCode.ok else { throw PTPError.response(storage.code, "SD kart erişimi") }
        var handles = Set<UInt32>()
        for storageID in try parsePTPIdentifiers(storage.data) where alive(gen) {
            // Format 0 requests all objects. Some cameras reject format-filtered requests.
            let reply = try transact(PTPCode.getObjectHandles, [storageID, 0, 0])
            guard reply.code == PTPCode.ok else { throw PTPError.response(reply.code, "SD kart listesi") }
            handles.formUnion(try parsePTPIdentifiers(reply.data))
        }
        guard alive(gen) else { throw PTPError.closed }
        return handles.sorted(by: >)
    }

    /// Worker queue only.
    private func teardown() {
        lock.lock()
        let sockets = [cmd, evt]
        cmd = nil; evt = nil
        lock.unlock()
        sockets.forEach { $0?.close() }
    }

    /// Publishes a socket so `stop()` can close it. Fails if this worker was stopped meanwhile.
    private func adopt(_ s: BlockingSocket, asEvent: Bool, _ gen: Int) throws {
        lock.lock()
        let ok = running && gen == generation
        if ok { if asEvent { evt = s } else { cmd = s } }
        lock.unlock()
        if !ok { s.close(); throw PTPError.closed }
    }

    // MARK: session

    private func session(_ gen: Int, diagnosticHost: String? = nil, card: Bool = false,
                         diagnostic: ((String) -> Void)? = nil) throws -> [UInt32] {
        if diagnostic == nil && !card { setState(.searching) }
        var sock: BlockingSocket?
        var host = ""
        let hosts = diagnosticHost.map { [$0] } ?? hostProvider()
        for h in hosts where alive(gen) {
            if diagnostic == nil && !card { setState(.connecting(h)) }
            let s = BlockingSocket(host: h, port: CameraLink.port, requireWiFi: requireWiFi)
            do { try s.open(timeout: 3); sock = s; host = h; break } catch { s.close() }
        }
        guard let c = sock else { throw PTPError.notFound }
        try adopt(c, asEvent: false, gen)
        log("TCP bağlandı: \(host)")
        diagnostic?("TCP bağlandı: \(host)")

        // Init command channel
        var w = ByteWriter()
        w.data.append(guid)
        w.utf16z("FilmLab")
        w.u32(0x0001_0000)
        try c.send(PTPIPPacket.make(PTPIPPacket.initCommandRequest, w.data))
        let (t1, b1) = try c.readPacket(timeout: 8)
        if t1 == PTPIPPacket.initFail { var r = ByteReader(b1); throw PTPError.initFail((try? r.u32()) ?? 0) }
        guard t1 == PTPIPPacket.initCommandAck else { throw PTPError.protocolError("InitCommandAck yok (\(t1))") }
        var r1 = ByteReader(b1)
        let connNumber = try r1.u32()

        // Init event channel
        let e = BlockingSocket(host: host, port: CameraLink.port, requireWiFi: requireWiFi)
        try e.open(timeout: 4)
        try adopt(e, asEvent: true, gen)
        var we = ByteWriter(); we.u32(connNumber)
        try e.send(PTPIPPacket.make(PTPIPPacket.initEventRequest, we.data))
        let (t2, b2) = try e.readPacket(timeout: 8)
        if t2 == PTPIPPacket.initFail { var r = ByteReader(b2); throw PTPError.initFail((try? r.u32()) ?? 0) }
        guard t2 == PTPIPPacket.initEventAck else { throw PTPError.protocolError("InitEventAck yok (\(t2))") }
        lock.lock()
        eventChannelDead = false
        lock.unlock()
        startEventReader(e, gen)

        // PTP session
        tid = 0
        let open = try transact(card ? PTPCode.sonyOpenContentsSession : PTPCode.openSession, card ? [1, 1] : [1])
        guard open.code == PTPCode.ok || open.code == PTPCode.sessionAlreadyOpen else {
            throw PTPError.response(open.code, card ? "Sony kart oturumu" : "OpenSession")
        }
        let di = try transact(PTPCode.getDeviceInfo, [])
        guard di.code == PTPCode.ok else { throw PTPError.response(di.code, "GetDeviceInfo") }
        let info = try PTPDeviceInfo.parse(di.data)
        log("Kamera: \(info.manufacturer) \(info.model)")

        if info.operations.contains(PTPCode.sonySDIOConnect) || info.vendorExtension == 0x11 {
            try sonyHandshake()
        }
        if card { return try cardHandles(gen) }
        propsSupported = info.operations.isEmpty || info.operations.contains(PTPCode.sonyGetAllDevicePropData)
        guard alive(gen) else { return [] }
        if diagnostic == nil {
            setState(.connected(model: info.model.isEmpty ? "Kamera" : info.model, host: host))
        } else {
            diagnostic?("PTP oturumu hazır: \(info.model)")
        }

        // Try any queued object first, then wait for a new shot.
        if try drain(gen, diagnostic: diagnostic) { return [] }
        var lastActivity = Date()
        var lastProbe = Date()
        while alive(gen) {
            let woke = eventSem.wait(timeout: .now() + 1.0) == .success
            while eventSem.wait(timeout: .now()) == .success {}   // coalesce bursts
            if !alive(gen) { break }
            if eventSocketFailed() { throw PTPError.closed }

            var pending = woke
            if propsSupported {
                pending = try objectsInMemory() > 0 || pending
                lastActivity = Date()
            } else if Date().timeIntervalSince(lastProbe) > 3 {
                pending = true; lastProbe = Date()
            }
            if pending {
                if try drain(gen, diagnostic: diagnostic) { return [] }
                lastActivity = Date()
            } else if Date().timeIntervalSince(lastActivity) > 8 {
                // keep-alive: detects a camera that was switched off
                let k = try transact(PTPCode.getDeviceInfo, [], timeout: 6)
                guard k.code == PTPCode.ok else { throw PTPError.response(k.code, "keep-alive") }
                lastActivity = Date()
            }
        }
        return []
    }

    private func sonyHandshake() throws {
        let a = try transact(PTPCode.sonySDIOConnect, [1, 0, 0])
        guard a.code == PTPCode.ok else {
            throw PTPError.response(a.code, "Sony bağlantı (Access Authen. Kapalı olmalı)")
        }
        _ = try transact(PTPCode.sonySDIOConnect, [2, 0, 0])
        var ext = try transact(PTPCode.sonyGetExtDeviceInfo, [0xC8])
        if ext.code != PTPCode.ok { ext = try transact(PTPCode.sonyGetExtDeviceInfo, [0x12C]) }
        log(String(format: "Sony ext bilgi: 0x%04X (%d bayt)", ext.code, ext.data.count))
        let c = try transact(PTPCode.sonySDIOConnect, [3, 0, 0])
        log(String(format: "Sony el sıkışma tamam: 0x%04X", c.code))
    }

    /// Pending shots according to Sony property 0xD215 (value > 0x8000 → images waiting).
    private func objectsInMemory() throws -> Int {
        let r = try transact(PTPCode.sonyGetAllDevicePropData, [], timeout: 8)
        guard r.code == PTPCode.ok, let v = SonyProps.currentValue(of: PTPCode.sonyObjectInMemory, in: r.data) else {
            log("0xD215 okunamadı → olay + yoklama moduna geçildi")
            propsSupported = false
            return 0
        }
        return v > 0x8000 ? Int(v - 0x8000) : 0
    }

    /// Returns true when a diagnostic saved a file and the session should finish.
    private func drain(_ gen: Int, diagnostic: ((String) -> Void)? = nil) throws -> Bool {
        for _ in 0..<60 where alive(gen) {
            let oi = try transact(PTPCode.getObjectInfo, [PTPCode.sonyShotHandle], timeout: 10)
            guard oi.code == PTPCode.ok, let obj = try? PTPObjectInfo.parse(oi.data), obj.size > 0 else {
                diagnostic?(String(format: "Kamera bekleyen dosya sunmadı (0x%04X)", oi.code))
                return false
            }
            diagnostic?("Kamera dosya sundu: \(obj.size) bayt")
            if diagnostic != nil, !["jpg", "jpeg"].contains((obj.filename as NSString).pathExtension.lowercased()) && !obj.filename.isEmpty {
                diagnostic?("Dosya JPEG olmadığı için alınmadı")
                return false
            }
            let result = try download(obj, skipIfKnown: !propsSupported, diagnostic: diagnostic)
            if diagnostic != nil { return result == .saved }
            if propsSupported {
                if try objectsInMemory() == 0 { return false }
            } else if result == .duplicate {
                return false   // stale info for an already-saved shot
            }
        }
        return false
    }

    private enum DownloadResult { case saved, duplicate, discarded }

    private func download(_ obj: PTPObjectInfo, handle: UInt32 = PTPCode.sonyShotHandle, skipIfKnown: Bool,
                          diagnostic: ((String) -> Void)?) throws -> DownloadResult {
        let fm = FileManager.default
        try? fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let defaultName = handle == PTPCode.sonyShotHandle ? "DSC_\(Int(Date().timeIntervalSince1970)).JPG" : "KART_\(handle).JPG"
        let filename = PhotoStore.safeName(obj.filename.isEmpty ? defaultName : obj.filename)
        let name = handle != PTPCode.sonyShotHandle && !["jpg", "jpeg"].contains((filename as NSString).pathExtension.lowercased())
            ? defaultName : filename
        // In polling mode the camera may report the last shot again: skip without re-downloading.
        if skipIfKnown, let a = try? fm.attributesOfItem(atPath: outputDir.appendingPathComponent(name).path),
           (a[.size] as? NSNumber)?.uint32Value == obj.size {
            diagnostic?("Dosya zaten FilmLab’de kayıtlı")
            return .duplicate
        }
        let part = outputDir.appendingPathComponent(".\(name).part")
        try? fm.removeItem(at: part)
        let attributes: [FileAttributeKey: Any]? = diagnostic == nil ? nil
            : [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        guard fm.createFile(atPath: part.path, contents: nil, attributes: attributes) else {
            throw PTPError.protocolError("geçici fotoğraf dosyası oluşturulamadı")
        }
        defer { try? fm.removeItem(at: part) }
        guard let fh = try? FileHandle(forWritingTo: part) else { throw PTPError.protocolError("dosya açılamadı") }
        var written: UInt64 = 0
        let started = Date()
        let r: (code: UInt16, params: [UInt32], data: Data)
        do {
            r = try transact(PTPCode.getObject, [handle], timeout: 20) { chunk in
                fh.write(chunk); written += UInt64(chunk.count)
            }
        } catch {
            fh.closeFile(); try? fm.removeItem(at: part)
            throw error
        }
        fh.closeFile()
        guard r.code == PTPCode.ok, written > 0,
              obj.size == 0xFFFF_FFFF || written == UInt64(obj.size) else {
            try? fm.removeItem(at: part)
            log(String(format: "Eksik aktarım atıldı: %@ (%llu/%u bayt, kod 0x%04X)", name, written, obj.size, r.code))
            diagnostic?("Dosya kaydedilmedi: eksik aktarım (\(written)/\(obj.size) bayt)")
            return .discarded
        }
        let secs = Date().timeIntervalSince(started)
        let ext = (name as NSString).pathExtension.lowercased()
        guard PhotoStore.imageExt.contains(ext) else {
            try? fm.removeItem(at: part)
            diagnostic?("Dosya kaydedilmedi: desteklenmeyen dosya türü")
            log("JPEG olmayan dosya atlandı: \(name) (kamerada 'JPEG Only' seçin)")
            return .discarded
        }
        var final = outputDir.appendingPathComponent(name)
        let stem = (name as NSString).deletingPathExtension
        var suffix = 1
        while fm.fileExists(atPath: final.path) {
            let existingSize = (try? fm.attributesOfItem(atPath: final.path)[.size] as? NSNumber)??.uint64Value
            if existingSize == written && (handle == PTPCode.sonyShotHandle || filesMatch(part, final)) {
                log("Zaten var, atlandı: \(final.lastPathComponent)")
                diagnostic?("Dosya zaten FilmLab’de kayıtlı")
                return .duplicate
            }
            final = outputDir.appendingPathComponent("\(stem)_\(suffix).\(ext)")
            suffix += 1
        }
        try fm.moveItem(at: part, to: final)
        log(String(format: "Alındı: %@ %.1f MB, %.1f sn (%dx%d)", final.lastPathComponent,
                   Double(written) / 1_048_576, secs, obj.width, obj.height))
        diagnostic?("Dosya kaydedildi: \(final.lastPathComponent) (\(written) bayt)")
        DispatchQueue.main.async {
            self.receivedCount += 1
            self.notifyStatus()
            if handle != PTPCode.sonyShotHandle {
                NotificationCenter.default.post(name: .photosChanged, object: nil)
            } else if diagnostic == nil { self.onPhoto?(final) }
        }
        return .saved
    }

    /// Compare collisions without loading two full-resolution files into memory.
    private func filesMatch(_ first: URL, _ second: URL) -> Bool {
        guard let a = try? FileHandle(forReadingFrom: first) else { return false }
        defer { a.closeFile() }
        guard let b = try? FileHandle(forReadingFrom: second) else { return false }
        defer { b.closeFile() }
        while true {
            let chunk = a.readData(ofLength: 64 * 1024)
            if chunk != b.readData(ofLength: 64 * 1024) { return false }
            if chunk.isEmpty { return true }
        }
    }

    // MARK: transactions

    @discardableResult
    private func transact(_ op: UInt16, _ params: [UInt32], timeout: TimeInterval = 8,
                          sink: ((Data) -> Void)? = nil) throws -> (code: UInt16, params: [UInt32], data: Data) {
        guard let c = cmd else { throw PTPError.closed }
        tid &+= 1
        let myTid = tid
        var w = ByteWriter()
        w.u32(1)            // data phase: none / data-in
        w.u16(op)
        w.u32(myTid)
        params.forEach { w.u32($0) }
        try c.send(PTPIPPacket.make(PTPIPPacket.operationRequest, w.data))

        var collected = Data()
        while true {
            let (type, body) = try c.readPacket(timeout: timeout)
            switch type {
            case PTPIPPacket.startData:
                break
            case PTPIPPacket.data, PTPIPPacket.endData:
                guard body.count >= 4 else { throw PTPError.protocolError("veri paketi") }
                let chunk = body.subdata(in: (body.startIndex + 4)..<body.endIndex)
                if let s = sink { s(chunk) } else { collected.append(chunk) }
            case PTPIPPacket.operationResponse:
                var r = ByteReader(body)
                let code = try r.u16()
                let rt = try r.u32()
                var ps: [UInt32] = []
                while r.remaining >= 4 { ps.append(try r.u32()) }
                if rt != myTid { log("Beklenmeyen işlem no \(rt) ≠ \(myTid)"); continue }
                return (code, ps, collected)
            case PTPIPPacket.probeRequest:
                try c.send(PTPIPPacket.make(PTPIPPacket.probeResponse))
            default:
                log("Bilinmeyen paket \(type)")
            }
        }
    }

    // MARK: event channel

    private func eventSocketFailed() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return eventChannelDead
    }

    private func markEventSocketFailed(_ socket: BlockingSocket, generation gen: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard running, generation == gen, evt === socket else { return false }
        eventChannelDead = true
        eventSem.signal()
        return true
    }

    private func startEventReader(_ e: BlockingSocket, _ gen: Int) {
        let t = Thread { [weak self] in
            while true {
                guard let self = self, self.alive(gen) else { return }
                do {
                    let (type, body) = try e.readPacket(timeout: 24 * 3600)
                    if type == PTPIPPacket.event {
                        var r = ByteReader(body)
                        let code = try r.u16()
                        _ = try r.u32()
                        let p1 = r.remaining >= 4 ? try r.u32() : 0
                        if code == PTPCode.evSonyObjectAdded || code == PTPCode.evObjectAdded || code == PTPCode.evCaptureComplete {
                            self.log(String(format: "Olay 0x%04X (0x%08X) → yeni çekim", code, p1))
                            self.eventSem.signal()
                        } else if code == PTPCode.evSonyPropertyChanged && p1 == UInt32(PTPCode.sonyObjectInMemory) {
                            self.eventSem.signal()
                        }
                    } else if type == PTPIPPacket.probeRequest {
                        try e.send(PTPIPPacket.make(PTPIPPacket.probeResponse))
                    }
                } catch {
                    // a reader left over from an earlier session must not flag the current one
                    guard self.markEventSocketFailed(e, generation: gen) else { return }
                    self.log("Olay kanalı kapandı: \(error)")
                    return
                }
            }
        }
        t.name = "ptpip.events"
        t.start()
    }

    // MARK: status

    private func setState(_ s: State, generation expected: Int? = nil) {
        DispatchQueue.main.async {
            if let expected = expected {
                self.lock.lock()
                let matches = self.generation == expected
                self.lock.unlock()
                guard matches else { return }
            }
            if self.state != s { self.state = s; self.notifyStatus() }
        }
    }

    private func notifyStatus() {
        NotificationCenter.default.post(name: .cameraStatusChanged, object: nil)
    }

    func log(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        let line = "\(f.string(from: Date())) \(s)"
        NSLog("[CameraLink] %@", s)
        DispatchQueue.main.async {
            self.logLines.append(line)
            if self.logLines.count > 80 { self.logLines.removeFirst(self.logLines.count - 80) }
        }
    }
}
