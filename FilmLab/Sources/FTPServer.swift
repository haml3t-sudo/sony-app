import Foundation
import Network

/// Minimal FTP server for the Sony A6700 "FTP Transfer" feature.
/// Camera setup: Passive Mode ON, Secure Protocol OFF, port = AppSettings.ftpPort.
final class FTPServer {
    static let shared = FTPServer()

    enum State: Equatable { case stopped, listening(String), failed(String) }

    private(set) var state: State = .stopped { didSet { notify() } }
    private(set) var lastClient: String?
    private(set) var receivedCount = 0
    private var listener: NWListener?
    private var sessions: [ObjectIdentifier: FTPSession] = [:]
    let queue = DispatchQueue(label: "ftp.server")

    func start() {
        stop()
        let settings = AppSettings.shared
        guard settings.ftpEnabled, let port = NWEndpoint.Port(rawValue: UInt16(clamping: settings.ftpPort)) else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: port)
            l.newConnectionHandler = { [weak self] conn in
                guard let self = self else { return }
                let s = FTPSession(conn, server: self)
                self.sessions[ObjectIdentifier(s)] = s
                s.start()
            }
            l.stateUpdateHandler = { [weak self] st in
                DispatchQueue.main.async {
                    switch st {
                    case .ready: self?.state = .listening(NetUtil.wifiAddress() ?? "?")
                    case .failed(let e): self?.state = .failed(e.localizedDescription)
                    default: break
                    }
                }
            }
            l.start(queue: queue)
            listener = l
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func stop() {
        listener?.cancel(); listener = nil
        queue.async { [weak self] in
            self?.sessions.values.forEach { $0.close() }
            self?.sessions.removeAll()
        }
        state = .stopped
    }

    func sessionEnded(_ s: FTPSession) { sessions[ObjectIdentifier(s)] = nil }

    func clientConnected(_ ip: String) {
        DispatchQueue.main.async { self.lastClient = ip; self.notify() }
    }

    func fileReceived(_ url: URL) {
        DispatchQueue.main.async {
            self.receivedCount += 1
            self.notify()
            NotificationCenter.default.post(name: .photosChanged, object: nil)
            if PhotoStore.imageExt.contains(url.pathExtension.lowercased()) {
                NotificationCenter.default.post(name: .newCameraPhoto, object: url)
            }
        }
    }

    private func notify() { NotificationCenter.default.post(name: .ftpStatusChanged, object: nil) }
}

final class FTPSession {
    private let conn: NWConnection
    private weak var server: FTPServer?
    private var buffer = Data()
    private var user = ""
    private var authed = false
    private var cwd = "/"
    private var renameFrom: String?
    private var dataListener: NWListener?
    private var dataConn: NWConnection?
    private var dataWaiters: [(NWConnection) -> Void] = []
    private var activeTarget: (String, UInt16)?
    private var closed = false

    init(_ conn: NWConnection, server: FTPServer) { self.conn = conn; self.server = server }

    private var queue: DispatchQueue { return server?.queue ?? DispatchQueue.global() }

    func start() {
        conn.stateUpdateHandler = { [weak self] st in
            guard let self = self else { return }
            switch st {
            case .ready:
                self.server?.clientConnected(self.peerIP)
                self.reply("220 FilmLab A6700 hazir")
                self.receive()
            case .failed, .cancelled: self.close()
            default: break
            }
        }
        conn.start(queue: queue)
    }

    func close() {
        if closed { return }
        closed = true
        closeData()
        conn.cancel()
        server?.sessionEnded(self)
    }

    private var peerIP: String {
        if case let .hostPort(host, _) = conn.endpoint { return NetUtil.clean("\(host)") }
        return "?"
    }

    private var localIP: String {
        if let ep = conn.currentPath?.localEndpoint, case let .hostPort(host, _) = ep {
            let s = NetUtil.clean("\(host)")
            if s.contains(".") { return s }
        }
        return NetUtil.wifiAddress() ?? "0.0.0.0"
    }

    private func reply(_ s: String) {
        conn.send(content: (s + "\r\n").data(using: .utf8), completion: .contentProcessed { _ in })
    }

    private func receive() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, done, err in
            guard let self = self else { return }
            if let d = data, !d.isEmpty { self.buffer.append(d); self.processLines() }
            if done || err != nil { self.close(); return }
            self.receive()
        }
    }

    private func processLines() {
        while let nl = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            var line = String(decoding: lineData, as: UTF8.self)
            if line.hasSuffix("\r") { line.removeLast() }
            if !line.isEmpty { handle(line) }
        }
    }

    private func handle(_ line: String) {
        let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
        let cmd = parts[0].uppercased()
        let arg = parts.count > 1 ? String(parts[1]) : ""
        let open: Set<String> = ["USER", "PASS", "QUIT", "FEAT", "SYST", "AUTH", "OPTS"]
        if !authed && !open.contains(cmd) { reply("530 Giris gerekli"); return }

        switch cmd {
        case "USER": user = arg; reply("331 Sifre?")
        case "PASS":
            let s = AppSettings.shared
            if user == s.ftpUser && arg == s.ftpPass { authed = true; reply("230 Hos geldin") }
            else { reply("530 Hatali kullanici/sifre") }
        case "AUTH": reply("502 TLS yok: kamerada Guvenli Protokol Kapali olmali")
        case "SYST": reply("215 UNIX Type: L8")
        case "FEAT": conn.send(content: "211-Ozellikler\r\n EPSV\r\n PASV\r\n SIZE\r\n UTF8\r\n211 Son\r\n".data(using: .utf8),
                               completion: .contentProcessed { _ in })
        case "OPTS", "TYPE", "MODE", "STRU", "NOOP": reply("200 OK")
        case "ALLO": reply("202 Gerek yok")
        case "PWD", "XPWD": reply("257 \"\(cwd)\"")
        case "CWD", "XCWD": cwd = resolve(arg); reply("250 OK")
        case "CDUP": cwd = (cwd as NSString).deletingLastPathComponent; if cwd.isEmpty { cwd = "/" }; reply("250 OK")
        case "MKD", "XMKD": reply("257 \"\(resolve(arg))\" olusturuldu")
        case "PASV":
            openPassive { [weak self] port in
                guard let self = self else { return }
                let ip = self.localIP.split(separator: ".").joined(separator: ",")
                self.reply("227 Pasif mod (\(ip),\(port >> 8),\(port & 255))")
            }
        case "EPSV": openPassive { [weak self] port in self?.reply("229 Pasif mod (|||\(port)|)") }
        case "PORT":
            closeData()
            let n = arg.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if n.count == 6 {
                activeTarget = (n[0..<4].map(String.init).joined(separator: "."), UInt16(clamping: n[4] * 256 + n[5]))
                reply("200 PORT OK")
            } else { reply("501 Hatali PORT") }
        case "STOR": store(arg, append: false)
        case "APPE": store(arg, append: true)
        case "SIZE":
            let u = PhotoStore.shared.cameraDir.appendingPathComponent(PhotoStore.safeName(arg))
            if let a = try? FileManager.default.attributesOfItem(atPath: u.path), let sz = a[.size] as? NSNumber { reply("213 \(sz)") }
            else { reply("550 Yok") }
        case "LIST", "NLST": sendList()
        case "DELE": reply("250 OK")
        case "RNFR": renameFrom = PhotoStore.safeName(arg); reply("350 Hedef?")
        case "RNTO":
            let store = PhotoStore.shared
            if let f = renameFrom {
                let from = store.cameraDir.appendingPathComponent(f)
                let to = store.uniqueURL(in: .camera, name: arg)
                if (try? FileManager.default.moveItem(at: from, to: to)) != nil { server?.fileReceived(to) }
            }
            renameFrom = nil; reply("250 OK")
        case "MDTM": reply("550 Yok")
        case "REST": reply("350 OK")
        case "ABOR": closeData(); reply("226 Iptal")
        case "QUIT": reply("221 Gule gule"); queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.close() }
        default: reply("502 Desteklenmiyor")
        }
    }

    private func resolve(_ p: String) -> String {
        if p.isEmpty { return "/" }
        let joined = p.hasPrefix("/") ? p : (cwd as NSString).appendingPathComponent(p)
        return (joined as NSString).standardizingPath
    }

    // MARK: data channel

    private func closeData() {
        dataConn?.cancel(); dataConn = nil
        dataListener?.cancel(); dataListener = nil
        dataWaiters.removeAll(); activeTarget = nil
    }

    private func openPassive(_ ready: @escaping (UInt16) -> Void) {
        closeData()
        guard let l = try? NWListener(using: .tcp) else { reply("425 Pasif port acilamadi"); return }
        l.newConnectionHandler = { [weak self] c in
            guard let self = self else { c.cancel(); return }
            self.dataConn = c
            c.start(queue: self.queue)
            self.dataListener?.cancel(); self.dataListener = nil
            let w = self.dataWaiters; self.dataWaiters.removeAll()
            w.forEach { $0(c) }
        }
        var fired = false
        l.stateUpdateHandler = { [weak self] st in
            guard let self = self else { return }
            switch st {
            case .ready:
                if !fired, let p = l.port?.rawValue { fired = true; ready(p) }
            case .failed: self.reply("425 Pasif port hatasi")
            default: break
            }
        }
        dataListener = l
        l.start(queue: queue)
    }

    private func withData(_ cb: @escaping (NWConnection) -> Void) {
        if let (host, port) = activeTarget, let p = NWEndpoint.Port(rawValue: port) {
            let c = NWConnection(host: NWEndpoint.Host(host), port: p, using: .tcp)
            dataConn = c; activeTarget = nil
            c.start(queue: queue)
            cb(c); return
        }
        if let c = dataConn { cb(c); return }
        if dataListener != nil { dataWaiters.append(cb); return }
        reply("425 Once PASV/EPSV/PORT")
    }

    private func store(_ name: String, append: Bool) {
        let store = PhotoStore.shared
        let final = append ? store.cameraDir.appendingPathComponent(PhotoStore.safeName(name))
                           : store.uniqueURL(in: .camera, name: name)
        let part = final.appendingPathExtension("part")
        let fm = FileManager.default
        if append, fm.fileExists(atPath: final.path) { try? fm.moveItem(at: final, to: part) }
        else { fm.createFile(atPath: part.path, contents: nil) }
        guard let fh = try? FileHandle(forWritingTo: part) else { reply("451 Dosya acilamadi"); return }
        fh.seekToEndOfFile()
        reply("150 Veri bekleniyor")
        withData { [weak self] dc in
            func loop() {
                dc.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, done, err in
                    if let d = data, !d.isEmpty { fh.write(d) }
                    if done || err != nil {
                        fh.closeFile()
                        try? fm.moveItem(at: part, to: final)
                        dc.cancel()
                        guard let self = self else { return }
                        self.dataConn = nil
                        self.reply(err == nil || done ? "226 Tamam" : "426 Aktarim kesildi")
                        self.server?.fileReceived(final)
                        return
                    }
                    loop()
                }
            }
            loop()
        }
    }

    private func sendList() {
        reply("150 Liste")
        withData { [weak self] dc in
            dc.send(content: Data(), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                dc.cancel()
                self?.dataConn = nil
                self?.reply("226 Liste tamam")
            })
        }
    }
}

enum NetUtil {
    static func clean(_ s: String) -> String {
        var r = s
        if let i = r.firstIndex(of: "%") { r = String(r[..<i]) }
        if r.hasPrefix("::ffff:") { r = String(r.dropFirst(7)) }
        return r
    }

    /// IPv4 of Wi-Fi (en0) or Personal Hotspot bridge (bridge100).
    static func wifiAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var found: [String: String] = [:]
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let ifa = p.pointee
            if let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: ifa.ifa_name)
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    found[name] = String(cString: host)
                }
            }
            ptr = ifa.ifa_next
        }
        return found["bridge100"] ?? found["en0"] ?? found.first { $0.key.hasPrefix("en") }?.value
    }
}
