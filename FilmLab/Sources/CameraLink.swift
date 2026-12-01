import Foundation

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

    func stop() {
        lock.lock()
        running = false
        generation += 1
        let sockets = [cmd, evt]
        lock.unlock()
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
                try session(gen)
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

    private func session(_ gen: Int) throws {
        setState(.searching)
        var sock: BlockingSocket?
        var host = ""
        for h in hostProvider() where alive(gen) {
            setState(.connecting(h))
            let s = BlockingSocket(host: h, port: CameraLink.port, requireWiFi: requireWiFi)
            do { try s.open(timeout: 3); sock = s; host = h; break } catch { s.close() }
        }
        guard let c = sock else { throw PTPError.notFound }
        try adopt(c, asEvent: false, gen)
        log("TCP bağlandı: \(host)")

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
        let open = try transact(PTPCode.openSession, [1])
        guard open.code == PTPCode.ok || open.code == PTPCode.sessionAlreadyOpen else {
            throw PTPError.response(open.code, "OpenSession")
        }
        let di = try transact(PTPCode.getDeviceInfo, [])
        guard di.code == PTPCode.ok else { throw PTPError.response(di.code, "GetDeviceInfo") }
        let info = try PTPDeviceInfo.parse(di.data)
        log("Kamera: \(info.manufacturer) \(info.model)")

        if info.operations.contains(PTPCode.sonySDIOConnect) || info.vendorExtension == 0x11 {
            try sonyHandshake()
        }
        propsSupported = info.operations.isEmpty || info.operations.contains(PTPCode.sonyGetAllDevicePropData)
        guard alive(gen) else { return }
        setState(.connected(model: info.model.isEmpty ? "Kamera" : info.model, host: host))

        // Collect anything shot while we were disconnected, then wait for new shots.
        try drain(gen)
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
                try drain(gen); lastActivity = Date()
            } else if Date().timeIntervalSince(lastActivity) > 8 {
                // keep-alive: detects a camera that was switched off
                let k = try transact(PTPCode.getDeviceInfo, [], timeout: 6)
                guard k.code == PTPCode.ok else { throw PTPError.response(k.code, "keep-alive") }
                lastActivity = Date()
            }
        }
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

    /// Downloads every queued shot (0xFFFFC001 returns the next one each time).
    private func drain(_ gen: Int) throws {
        for _ in 0..<60 where alive(gen) {
            let oi = try transact(PTPCode.getObjectInfo, [PTPCode.sonyShotHandle], timeout: 10)
            guard oi.code == PTPCode.ok, let obj = try? PTPObjectInfo.parse(oi.data), obj.size > 0 else { return }
            let fresh = try download(obj, skipIfKnown: !propsSupported)
            if propsSupported {
                if try objectsInMemory() == 0 { return }
            } else if !fresh {
                return   // stale info for an already-saved shot → nothing new queued
            }
        }
    }

    /// Returns false if the file was a duplicate of one already saved.
    private func download(_ obj: PTPObjectInfo, skipIfKnown: Bool) throws -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let name = PhotoStore.safeName(obj.filename.isEmpty ? "DSC_\(Int(Date().timeIntervalSince1970)).JPG" : obj.filename)
        // In polling mode the camera may report the last shot again: skip without re-downloading.
        if skipIfKnown, let a = try? fm.attributesOfItem(atPath: outputDir.appendingPathComponent(name).path),
           (a[.size] as? NSNumber)?.uint32Value == obj.size {
            return false
        }
        let part = outputDir.appendingPathComponent(".\(name).part")
        try? fm.removeItem(at: part)
        fm.createFile(atPath: part.path, contents: nil)
        guard let fh = try? FileHandle(forWritingTo: part) else { throw PTPError.protocolError("dosya açılamadı") }
        var written: UInt64 = 0
        let started = Date()
        let r: (code: UInt16, params: [UInt32], data: Data)
        do {
            r = try transact(PTPCode.getObject, [PTPCode.sonyShotHandle], timeout: 20) { chunk in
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
            return true
        }
        let secs = Date().timeIntervalSince(started)
        let ext = (name as NSString).pathExtension.lowercased()
        guard PhotoStore.imageExt.contains(ext) else {
            try? fm.removeItem(at: part)
            log("JPEG olmayan dosya atlandı: \(name) (kamerada 'JPEG Only' seçin)")
            return true
        }
        var final = outputDir.appendingPathComponent(name)
        if let a = try? fm.attributesOfItem(atPath: final.path), (a[.size] as? NSNumber)?.uint64Value == written {
            try? fm.removeItem(at: part)
            log("Zaten var, atlandı: \(name)")
            return false
        }
        if fm.fileExists(atPath: final.path) {
            let stem = (name as NSString).deletingPathExtension
            var i = 1
            repeat { final = outputDir.appendingPathComponent("\(stem)_\(i).\(ext)"); i += 1 } while fm.fileExists(atPath: final.path)
        }
        try fm.moveItem(at: part, to: final)
        log(String(format: "Alındı: %@ %.1f MB, %.1f sn (%dx%d)", final.lastPathComponent,
                   Double(written) / 1_048_576, secs, obj.width, obj.height))
        DispatchQueue.main.async {
            self.receivedCount += 1
            self.notifyStatus()
            self.onPhoto?(final)
        }
        return true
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

    private func setState(_ s: State) {
        DispatchQueue.main.async {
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
