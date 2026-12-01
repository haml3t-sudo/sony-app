import UIKit

/// One attempt against the already available camera network. All lifecycle methods run on main.
final class LockedTransferDiagnostic {
    static let shared = LockedTransferDiagnostic()

    private var armedHost: String?
    private var attempt: UUID?
    private var started = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    var isRunning: Bool { return attempt != nil }

    private var cameraHost: String?

    func arm() {
        guard AppSettings.shared.cameraEnabled,
              case .connected(_, let host) = CameraLink.shared.state else {
            BLEDiag.shared.log("Kilitli JPEG deneyi için önce kameranın bağlı (yeşil) olmasını bekleyin")
            return
        }
        armedHost = host
        BLEDiag.shared.log("Kilitli JPEG deneyi hazır. Telefonu kilitleyin ve birkaç saniye sonra JPEG çekin.")
    }

    func enteredBackground() {
        guard let host = armedHost else { return }
        armedHost = nil
        cameraHost = host
        let id = UUID()
        attempt = id
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Locked camera JPEG") { [weak self] in
            self?.finish("iOS arka plan süresini sonlandırdı")
        }
        guard backgroundTask != .invalid else {
            finish("iOS arka plan süresi vermedi")
            return
        }
        BLEDiag.shared.log("Kilitli JPEG deneyi: arka plan penceresi başladı")
        // Control attempt if no relevant BLE value arrives. A timer is not evidence of a BLE wake.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self = self, self.attempt == id else { return }
            self.start(trigger: "zamanlayıcı")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 17) { [weak self] in
            guard let self = self, self.attempt == id else { return }
            self.finish("17 saniyelik deney penceresi kapandı")
        }
    }

    func cameraNotification(_ id: String) {
        guard ["FF02", "CC09", "CC0F"].contains(id) else { return }
        start(trigger: "Bluetooth \(id)")
    }

    private func start(trigger: String) {
        guard let id = attempt, let host = cameraHost, !started,
              UIApplication.shared.applicationState == .background else { return }
        BLEDiag.shared.log("Kilitli JPEG deneyi: PTP başlatılıyor (tetik: \(trigger))")
        started = CameraLink.shared.startLockedDiagnostic(host: host, report: { message in
            DispatchQueue.main.async {
                BLEDiag.shared.log("Kilitli JPEG deneyi: " + message)
            }
        }, completion: { [weak self] in
            guard let self = self, self.attempt == id else { return }
            self.started = false
            self.finish("PTP denemesi sona erdi")
        })
        if !started { finish("Kamera bağlantısı başka bir işlem tarafından kullanılıyor") }
    }

    func cancel() {
        let wasArmed = armedHost != nil
        armedHost = nil
        if attempt != nil {
            finish("Deney durduruldu")
        } else if wasArmed {
            BLEDiag.shared.log("Kilitli JPEG deneyi iptal edildi")
        }
    }

    private func finish(_ message: String) {
        guard attempt != nil else { return }
        attempt = nil
        cameraHost = nil
        if started { CameraLink.shared.stop() }
        started = false
        BLEDiag.shared.log("Kilitli JPEG deneyi: " + message)
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }
}
