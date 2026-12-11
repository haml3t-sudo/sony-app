import UIKit
import NetworkExtension

/// Joins the camera's Wi-Fi Direct network from inside the app (NEHotspotConfiguration, iOS 11+),
/// so the user does not have to pick "DIRECT-…" in Settings every time.
/// Needs the Hotspot Configuration entitlement; without it `apply` fails and we report that.
enum WifiJoiner {
    // iOS 12 returns this NSError domain but does not export the SDK constant.
    private static let hotspotErrorDomain = "NEHotspotConfigurationErrorDomain"
    private static var lastAttempt = Date.distantPast
    private static var joining = false
    private static var declinedSSID: String?
    private(set) static var lastResult = ""

    static func recoverCamera() {
        guard UIApplication.shared.applicationState == .active,
              AppSettings.shared.cameraEnabled, !joining else { return }
        if BLEDiag.shared.recoverWiFiIfEnabled() { return }
        joinSavedCamera()
    }

    static func joinSavedCamera(interactive: Bool = false, completion: ((String) -> Void)? = nil) {
        let settings = AppSettings.shared
        join(ssid: settings.cameraSSID.trimmingCharacters(in: .whitespacesAndNewlines),
             passphrase: settings.cameraPass, interactive: interactive, completion: completion)
    }

    // Called on the main queue.
    static func join(ssid: String, passphrase: String, interactive: Bool, viaBluetooth: Bool = false,
                     completion: ((String) -> Void)? = nil) {
        guard !ssid.isEmpty else { completion?("Kamera Wi-Fi adı girilmemiş"); return }
        guard UIApplication.shared.applicationState == .active else {
            completion?("Wi-Fi'ye katılmak için FilmLab'i açın"); return
        }
        guard !joining else { completion?("Wi-Fi katılma isteği zaten açık"); return }
        if !interactive {
            guard declinedSSID != ssid else { return }
            guard viaBluetooth || Date().timeIntervalSince(lastAttempt) >= 15 else { return }
        }
        let configuration = passphrase.isEmpty ? NEHotspotConfiguration(ssid: ssid)
            : NEHotspotConfiguration(ssid: ssid, passphrase: passphrase, isWEP: false)
        // The camera runs its own network. Ask iOS to move off the current network
        // while FilmLab is in use, even when the phone already has working Wi-Fi.
        configuration.joinOnce = ssid.uppercased().hasPrefix("DIRECT-")
        joining = true
        lastAttempt = Date()
        NEHotspotConfigurationManager.shared.apply(configuration) { error in
            DispatchQueue.main.async {
                joining = false
                lastAttempt = Date()
                let e = error as NSError?
                if e?.domain == hotspotErrorDomain,
                   e?.code == NEHotspotConfigurationError.userDenied.rawValue {
                    declinedSSID = ssid
                } else if e == nil || (e?.domain == hotspotErrorDomain &&
                                        e?.code == NEHotspotConfigurationError.alreadyAssociated.rawValue) {
                    if declinedSSID == ssid { declinedSSID = nil }
                    if AppSettings.shared.cameraEnabled, UIApplication.shared.applicationState == .active {
                        CameraLink.shared.start()
                    }
                }
                let message = describe(e)
                lastResult = message
                CameraLink.shared.log("Wi-Fi: " + message)
                completion?(message)
            }
        }
    }

    private static func describe(_ error: NSError?) -> String {
        guard let e = error else {
            return "iOS katılma isteğini kabul etti. Kamera bağlantısı doğrulanıyor."
        }
        if e.domain == hotspotErrorDomain {
            switch e.code {
            case NEHotspotConfigurationError.alreadyAssociated.rawValue:
                return "Cihaz bu ağla zaten ilişkili"
            case NEHotspotConfigurationError.userDenied.rawValue:
                return "Katılma isteği reddedildi"
            case NEHotspotConfigurationError.invalidWPAPassphrase.rawValue:
                return "Wi-Fi şifresi geçersiz (8–63 karakter)"
            case NEHotspotConfigurationError.applicationIsNotInForeground.rawValue:
                return "Uygulama ön planda değilken Wi-Fi değiştirilemedi"
            default: break
            }
        }
        return "Otomatik katılma olmadı (\(e.code)): \(e.localizedDescription). Ayarlar → Wi-Fi'den bağlanın."
    }
}
