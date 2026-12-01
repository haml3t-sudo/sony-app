import CoreBluetooth
import UIKit

/// Bluetooth LE **diagnostic** for the a6700. It answers questions that only the real camera can answer:
/// which services it exposes, whether the shutter produces a notification, whether that notification
/// wakes the app while the phone is locked, and whether the camera's Wi-Fi can be switched on over BLE.
///
/// Wi-Fi handoff writes CC08 = 01 on request or when the experimental setting is enabled.
/// The command was reported on an α7C II and has not been verified on the a6700.
/// Credentials (CC06/CC07) are kept in memory only and never logged.
final class BLEDiag: NSObject {
    static let shared = BLEDiag()
    private static let restoreID = "com.filmlab.a6700.blediag"
    private static let enabledKey = "bleDiagEnabled"
    private static let peripheralKey = "bleDiagPeripheral"

    private static let services = ["CC00", "FF00", "DD00"].map {
        CBUUID(string: "8000\($0)-\($0)-FFFF-FFFF-FFFFFFFFFFFF")
    }
    /// Only these values are written to the log as bytes; everything else is logged as a length.
    private static let loggable: Set<String> = ["CC01", "CC03", "CC05", "CC09", "CC0E", "CC0F", "CC10",
                                                "FF02", "DD01", "2A19", "2A24", "2A26"]
    /// Status characteristics the third-party test subscribed to before writing CC08.
    private static let statusChars = ["CC09", "CC10", "CC0F", "CC03", "CC0E"]

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var chars: [String: CBCharacteristic] = [:]
    private var pendingServices = 0
    private var readQueue: [CBCharacteristic] = []
    private var reading: CBCharacteristic?
    private var drops: [Date] = []

    private var ssid: String?
    private var passphrase: String?
    private var experimentActive = false
    private var joinRequested = false
    private var lastProbe = Date.distantPast
    private var lastAutoHandoff = Date.distantPast
    private var handoffID = UUID()
    private var interactiveHandoff = false
    private var manualRequest: UUID?

    var autoHandoffEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "bleAutoHandoff") }
        set {
            UserDefaults.standard.set(newValue, forKey: "bleAutoHandoff")
            if newValue && !isEnabled { start() }
            if !newValue && !interactiveHandoff { resetHandoff() }
        }
    }

    /// Called after the PTP worker has failed to reach the camera.
    func recoverWiFiIfEnabled() -> Bool {
        guard autoHandoffEnabled, isEnabled, UIApplication.shared.applicationState == .active else { return false }
        if experimentActive || manualRequest != nil { return true }
        guard Date().timeIntervalSince(lastAutoHandoff) >= 45,
              let p = peripheral,
              p.identifier.uuidString == UserDefaults.standard.string(forKey: BLEDiag.peripheralKey),
              canStartHandoff else { return false }
        lastAutoHandoff = Date()
        return writeWifiOn(interactive: false)
    }

    private var canStartHandoff: Bool {
        return peripheral?.state == .connected && chars["CC08"]?.properties.contains(.write) == true
            && chars["CC09"]?.isNotifying == true
            && BLEDiag.statusChars.allSatisfy { chars[$0] == nil || chars[$0]?.isNotifying == true }
            && ["CC06", "CC07"].allSatisfy { chars[$0]?.properties.contains(.read) == true }
    }

    private func resetHandoff() {
        handoffID = UUID()
        experimentActive = false
        joinRequested = false
        interactiveHandoff = false
        ssid = nil
        passphrase = nil
    }

    private(set) var isEnabled: Bool {
        get { return UserDefaults.standard.bool(forKey: BLEDiag.enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: BLEDiag.enabledKey) }
    }

    // MARK: public

    /// Call from didFinishLaunching: iOS needs the manager to exist again to restore a Bluetooth session.
    func resumeIfEnabled() {
        if isEnabled { makeCentral() }
    }

    func becameActive() {
        guard isEnabled else { return }
        if peripheral == nil { findCamera() }
        continueManualHandoff()
    }

    func start() {
        isEnabled = true
        drops = []
        log("Teşhis başlatıldı")
        if central == nil { makeCentral() } else { findCamera() }
    }

    func stop() {
        isEnabled = false
        manualRequest = nil
        resetHandoff()
        central?.stopScan()
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil
        chars = [:]
        readQueue = []
        reading = nil
        ssid = nil; passphrase = nil
        log("Teşhis durduruldu")
    }

    func rereadAll() {
        guard let p = peripheral, p.state == .connected else { log("Kamera bağlı değil"); return }
        guard !experimentActive else { return }
        readQueue = chars.values.filter { $0.properties.contains(.read) }
            .sorted { shortID($0.uuid) < shortID($1.uuid) }
        readNext()
    }

    func joinCameraWiFi() {
        guard manualRequest == nil, !experimentActive else { return }
        if writeWifiOn(interactive: true, logIfUnavailable: false) { return }
        let request = UUID()
        manualRequest = request
        start()
        log("Bluetooth ve kamera Wi-Fi bilgileri bekleniyor")
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self = self, self.manualRequest == request else { return }
            self.manualRequest = nil
            self.log("Bluetooth üzerinden Wi-Fi hazırlanamadı")
            self.trySavedWiFi(interactive: true)
        }
    }

    private func continueManualHandoff() {
        guard manualRequest != nil, UIApplication.shared.applicationState == .active,
              canStartHandoff, reading == nil else { return }
        manualRequest = nil
        writeWifiOn(interactive: true)
    }

    /// Writes CC08 = 01 after `delay` seconds. A delay lets the tester lock the phone first.
    func runWifiExperiment(delay: TimeInterval) {
        let request = handoffID
        var task = UIBackgroundTaskIdentifier.invalid
        let end = {
            if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid }
        }
        task = UIApplication.shared.beginBackgroundTask(withName: "ble-wifi-test", expirationHandler: end)
        log("Wi-Fi denemesi \(Int(delay)) sn sonra" + (delay > 0 ? " → şimdi ekranı kilitleyin" : ""))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard self.isEnabled, self.handoffID == request else { end(); return }
            self.writeWifiOn(interactive: true)
            // keep the app awake long enough to see the status change and the join result
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { end() }
        }
    }

    @discardableResult
    private func writeWifiOn(interactive: Bool, logIfUnavailable: Bool = true) -> Bool {
        guard !experimentActive, reading == nil else { return false }
        guard canStartHandoff, let p = peripheral, let c = chars["CC08"] else {
            if logIfUnavailable { log("Kameranın Bluetooth üzerinden Wi-Fi açma özellikleri hazır değil") }
            return false
        }
        resetHandoff()
        experimentActive = true
        interactiveHandoff = interactive
        let request = handoffID
        log("Bluetooth üzerinden kameranın Wi-Fi'si açılıyor (deneysel)")
        p.writeValue(Data([0x01]), for: c, type: .withResponse)
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self = self, self.handoffID == request else { return }
            self.log("Bluetooth ile Wi-Fi açma zaman aşımı")
            self.failHandoff()
        }
        return true
    }

    private func failHandoff() {
        let interactive = interactiveHandoff
        resetHandoff()
        trySavedWiFi(interactive: interactive)
    }

    private func trySavedWiFi(interactive: Bool) {
        guard interactive || AppSettings.shared.cameraEnabled else { return }
        log("Kayıtlı kamera ağı deneniyor")
        WifiJoiner.joinSavedCamera(interactive: interactive) { [weak self] message in self?.log(message) }
    }

    // MARK: internals

    private func makeCentral() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: BLEDiag.restoreID])
    }

    private func findCamera() {
        guard let c = central, c.state == .poweredOn, isEnabled else { return }
        if let p = peripheral {
            if p.state == .connected { discover(p) } else { connect(p) }
            return
        }
        if let s = UserDefaults.standard.string(forKey: BLEDiag.peripheralKey), let id = UUID(uuidString: s),
           let p = c.retrievePeripherals(withIdentifiers: [id]).first {
            log("Kayıtlı cihaza bağlanılıyor: \(p.name ?? "?")")
            connect(p)
        } else if let p = c.retrieveConnectedPeripherals(withServices: BLEDiag.services).first {
            log("Sisteme zaten bağlı cihaz bulundu: \(p.name ?? "?")")
            connect(p)
        }
        if peripheral == nil {
            log("Taranıyor (kamerada Bluetooth açık olmalı)")
            let services = UIApplication.shared.applicationState == .active ? nil : BLEDiag.services
            c.scanForPeripherals(withServices: services, options: nil)
        }
    }

    private func connect(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        central?.connect(p, options: nil)   // never times out; completes when the camera is in range
    }

    private func discover(_ p: CBPeripheral) {
        chars = [:]
        readQueue = []
        reading = nil
        p.discoverServices(nil)
    }

    private func shortID(_ u: CBUUID) -> String {
        let s = u.uuidString.uppercased()
        if s.count == 36, s.hasPrefix("0000"), s.hasSuffix("-0000-1000-8000-00805F9B34FB") {
            return String(s.dropFirst(4).prefix(4))
        }
        let parts = s.split(separator: "-")
        if parts.count == 5, parts[0].count == 8, parts[1].count == 4,
           s.hasSuffix("-FFFF-FFFF-FFFFFFFFFFFF"), parts[0].hasPrefix("80") {
            for family in ["CC", "DD", "FF", "EE"] where parts[1] == Substring(family + "00") {
                let field = String(parts[0].suffix(4))
                if field.hasPrefix(family) && field != family + "00" {
                    return field
                }
                if field == family + "00" {
                    return family + String(parts[0].dropFirst(2).prefix(2))
                }
            }
        }
        return s
    }

    private func propsText(_ p: CBCharacteristicProperties) -> String {
        var a: [String] = []
        if p.contains(.read) { a.append("oku") }
        if p.contains(.write) { a.append("yaz") }
        if p.contains(.writeWithoutResponse) { a.append("yaz-yanıtsız") }
        if p.contains(.notify) { a.append("bildirim") }
        if p.contains(.indicate) { a.append("indicate") }
        return a.joined(separator: ",")
    }

    private func hex(_ d: Data) -> String {
        let head = d.prefix(64).map { String(format: "%02X", $0) }.joined(separator: " ")
        return d.count > 64 ? head + " …" : head
    }

    private func readNext() {
        guard reading == nil, let p = peripheral, p.state == .connected, !readQueue.isEmpty else { return }
        let next = readQueue.removeFirst()
        reading = next
        p.readValue(for: next)
    }

    private func hint(_ error: Error) {
        let e = error as NSError
        guard e.domain == CBATTErrorDomain,
              e.code == CBATTError.insufficientAuthentication.rawValue
                || e.code == CBATTError.insufficientEncryption.rawValue else { return }
        log("Eşleştirme gerekli: kamerada MENU → Ağ → Bluetooth → Eşleştirme ekranını açın, sonra Durdur → Başlat")
    }

    /// CC06 / CC07: third-party finding (α7C II) is a 3-byte header followed by text.
    private func credential(_ d: Data) -> String? {
        guard d.count > 3 else { return nil }
        let body = d.dropFirst(3).prefix { $0 != 0 }
        guard !body.isEmpty else { return nil }
        return String(bytes: body, encoding: .utf8)
    }

    /// CC09 entries are assumed to be [length][tag, big-endian][value…]; tag 0x0001 = Wi-Fi status.
    private func wifiStatus(_ d: Data) -> UInt8? {
        let b = [UInt8](d)
        var i = 0
        while i < b.count {
            let n = Int(b[i])
            guard n >= 2, i + n < b.count else { return nil }
            if b[i + 1] == 0 && b[i + 2] == 1 && n >= 3 { return b[i + 3] }
            i += n + 1
        }
        return nil
    }

    private func handle(_ id: String, _ d: Data) {
        switch id {
        case "CC06":
            ssid = credential(d)
            log("CC06: \(d.count) bayt, ağ adı \(ssid.map { "\($0.count) karakter, DIRECT- ile \($0.hasPrefix("DIRECT-") ? "başlıyor" : "başlamıyor")" } ?? "çözülemedi")")
        case "CC07":
            passphrase = credential(d)
            log("CC07: \(d.count) bayt, şifre \(passphrase.map { "\($0.count) karakter" } ?? "çözülemedi") (değer kaydedilmez)")
        default:
            if BLEDiag.loggable.contains(id) { log("\(id) = \(hex(d))") }
            else { log("\(id): \(d.count) bayt (değer gizlendi)") }
        }
        if id == "CC09", let st = wifiStatus(d) {
            log("Wi-Fi durumu (varsayılan çözümleme): \(st)")
            if experimentActive && st == 2 && !joinRequested {
                joinRequested = true
                ssid = nil; passphrase = nil
                readQueue = ["CC06", "CC07"].compactMap { chars[$0] }
            }
        }
        if experimentActive && joinRequested, let s = ssid, let p = passphrase {
            let interactive = interactiveHandoff
            guard s.hasPrefix("DIRECT-"), (8...63).contains(p.utf8.count) else {
                log("Kameranın Wi-Fi bilgileri geçerli biçimde okunamadı")
                failHandoff()
                return
            }
            resetHandoff()
            log("Kameranın ağına katılma deneniyor")
            WifiJoiner.join(ssid: s, passphrase: p, interactive: interactive, viaBluetooth: true) { [weak self] msg in
                self?.log("Katılma sonucu: \(msg)")
                if !AppSettings.shared.cameraEnabled { self?.probeCamera(after: 3) }
            }
        }
    }

    /// Is the camera reachable on TCP 15740 right now? Skipped while CameraLink holds a session.
    private func probeCamera(after delay: TimeInterval = 0) {
        if case .connected = CameraLink.shared.state { return }
        guard Date().timeIntervalSince(lastProbe) > 5 else { return }
        lastProbe = Date()
        var task = UIBackgroundTaskIdentifier.invalid
        let end = {
            if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid }
        }
        task = UIApplication.shared.beginBackgroundTask(withName: "ble-probe", expirationHandler: end)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) {
            var result = "yanıt yok"
            for h in CameraLink.defaultHosts() {
                let started = Date()
                let s = BlockingSocket(host: h, port: 15740, requireWiFi: true)
                do {
                    try s.open(timeout: 2)
                    s.close()
                    result = "\(h) açık (\(Int(Date().timeIntervalSince(started) * 1000)) ms)"
                    break
                } catch { s.close() }
            }
            DispatchQueue.main.async {
                self.log("TCP 15740 yoklaması: \(result)")
                end()
            }
        }
    }

    /// Log line with the app/phone state, which is what the locked-screen test is about. Main thread only.
    func log(_ s: String) {
        let app = UIApplication.shared
        let state = app.applicationState == .active ? "ön" : (app.applicationState == .background ? "arka" : "geçiş")
        let lock = app.isProtectedDataAvailable ? "açık" : "kilitli"
        BLELog.shared.append("[\(state)/\(lock) wifi:\(NetUtil.wifiAddress() ?? "yok")] \(s)")
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEDiag: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        log("Bluetooth durumu: \(c.state.rawValue) (5 = açık, 3 = izin yok, 4 = kapalı)")
        if c.state == .poweredOn { findCamera() }
    }

    func centralManager(_ c: CBCentralManager, willRestoreState dict: [String: Any]) {
        let list = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        log("Sistem Bluetooth oturumunu geri yükledi (\(list.count) cihaz)")
        if let p = list.first { peripheral = p; p.delegate = self }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber) {
        guard isEnabled, peripheral == nil else { return }
        guard let m = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data, m.count >= 4 else { return }
        let b = [UInt8](m.prefix(4))
        guard b[0] == 0x2D, b[1] == 0x01 else { return }            // Sony company id 0x012D
        log("Sony reklamı: \(p.name ?? "?") RSSI \(rssi) veri \(hex(m))")
        guard b[2] == 0x03, b[3] == 0x00 else { return }            // device type: camera
        c.stopScan()
        connect(p)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        guard isEnabled, p === peripheral else { return }
        c.stopScan()
        UserDefaults.standard.set(p.identifier.uuidString, forKey: BLEDiag.peripheralKey)
        log("BLE bağlandı: \(p.name ?? "?")")
        discover(p)
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        log("BLE bağlanamadı: \(error?.localizedDescription ?? "?")")
        reconnect(p)
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p === peripheral else { return }
        resetHandoff()
        log("BLE koptu: \(error?.localizedDescription ?? "istek üzerine")")
        chars = [:]
        readQueue = []
        reading = nil
        reconnect(p)
    }

    private func reconnect(_ p: CBPeripheral) {
        guard isEnabled, p.identifier == peripheral?.identifier else { return }
        drops = drops.filter { Date().timeIntervalSince($0) < 20 } + [Date()]
        guard drops.count < 5 else {
            log("Bluetooth yeniden bağlanmadan önce 20 saniye bekliyor")
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self, weak p] in
                guard let self = self, let p = p, self.isEnabled, self.peripheral === p,
                      self.central?.state == .poweredOn, p.state == .disconnected else { return }
                self.drops = []
                self.connect(p)
            }
            return
        }
        connect(p)
    }
}

// MARK: - CBPeripheralDelegate

extension BLEDiag: CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard isEnabled, p === peripheral else { return }
        if let e = error { log("Servis keşfi hatası: \(e.localizedDescription)"); return }
        let list = p.services ?? []
        pendingServices = list.count
        log("Servisler: " + list.map { $0.uuid.uuidString }.joined(separator: ", "))
        list.forEach { p.discoverCharacteristics(nil, for: $0) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard isEnabled, p === peripheral else { return }
        if let e = error { log("Özellik keşfi hatası \(s.uuid.uuidString): \(e.localizedDescription)") }
        for c in s.characteristics ?? [] {
            let id = shortID(c.uuid)
            chars[id] = c
            log("  \(s.uuid.uuidString.prefix(8)) / \(id): \(propsText(c.properties))")
        }
        pendingServices -= 1
        guard pendingServices == 0 else { return }
        let all = chars.sorted { $0.key < $1.key }
        // status characteristics first, then everything else that can notify
        let first = BLEDiag.statusChars.compactMap { chars[$0] }
        let rest = all.map { $0.value }.filter { !first.contains($0) }
        for c in first + rest where !c.properties.intersection([.notify, .indicate]).isEmpty {
            p.setNotifyValue(true, for: c)
        }
        if manualRequest == nil { rereadAll() }
        continueManualHandoff()
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard isEnabled, p === peripheral else { return }
        let id = shortID(c.uuid)
        if let e = error { log("\(id) bildirimine abone olunamadı: \(e.localizedDescription)"); hint(e) }
        else { log("\(id) bildirimi \(c.isNotifying ? "açık" : "kapalı")") }
        continueManualHandoff()
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard isEnabled, p === peripheral else { return }
        let id = shortID(c.uuid)
        if reading === c { reading = nil }
        if let e = error {
            log("\(id) okunamadı: \(e.localizedDescription)")
            hint(e)
        } else if let d = c.value {
            handle(id, d)
            if c.isNotifying && UIApplication.shared.applicationState != .active { probeCamera() }
        }
        readNext()
        continueManualHandoff()
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        guard isEnabled, p === peripheral else { return }
        if let e = error {
            log("\(shortID(c.uuid)) yazma reddedildi: \(e.localizedDescription)")
            hint(e)
            if experimentActive { failHandoff() }
        } else {
            log("\(shortID(c.uuid)) yazma onaylandı (Wi-Fi'nin açıldığını CC09 gösterir)")
        }
    }
}

// MARK: - persistent log

/// Survives termination and relaunch: Documents/ble-log.txt (also visible in the Files app).
final class BLELog {
    static let shared = BLELog()
    static let changed = Notification.Name("bleLogChanged")
    let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ble-log.txt")
    private let q = DispatchQueue(label: "blelog")
    private let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    func append(_ s: String) {
        let date = Date()
        q.async {
            let line = Data("\(self.stamp.string(from: date)) \(s)\n".utf8)
            let fm = FileManager.default
            if let size = (try? fm.attributesOfItem(atPath: self.url.path))?[.size] as? NSNumber, size.intValue > 1_000_000 {
                let old = self.url.deletingPathExtension().appendingPathExtension("old.txt")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: self.url, to: old)
            }
            if !fm.fileExists(atPath: self.url.path) {
                // writable while the phone is locked (after the first unlock since reboot)
                fm.createFile(atPath: self.url.path, contents: nil,
                              attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            }
            if let h = try? FileHandle(forWritingTo: self.url) {
                h.seekToEndOfFile(); h.write(line); h.closeFile()
            }
            DispatchQueue.main.async { NotificationCenter.default.post(name: BLELog.changed, object: nil) }
        }
    }

    func tail(_ maxLines: Int) -> String {
        return q.sync {
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            return text.split(separator: "\n").suffix(maxLines).joined(separator: "\n")
        }
    }

    func clear() {
        q.async {
            try? FileManager.default.removeItem(at: self.url)
            DispatchQueue.main.async { NotificationCenter.default.post(name: BLELog.changed, object: nil) }
        }
    }
}
