import Foundation
import NetworkExtension

/// Joins the camera's Wi-Fi Direct network from inside the app (NEHotspotConfiguration, iOS 11+),
/// so the user does not have to pick "DIRECT-…" in Settings every time.
/// Needs the Hotspot Configuration entitlement; without it `apply` fails and we report that.
enum WifiJoiner {
    private static var lastAttempt = Date.distantPast
    private(set) static var lastResult = ""

    static var isConfigured: Bool { return !AppSettings.shared.cameraSSID.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Throttled (once per 20 s) automatic join. Calls back on the main queue.
    static func joinIfNeeded(force: Bool = false, completion: ((String) -> Void)? = nil) {
        let s = AppSettings.shared
        let ssid = s.cameraSSID.trimmingCharacters(in: .whitespaces)
        guard !ssid.isEmpty else { completion?("Kamera Wi-Fi adı girilmemiş"); return }
        guard force || Date().timeIntervalSince(lastAttempt) > 20 else { return }
        lastAttempt = Date()
        let pass = s.cameraPass
        let cfg = pass.isEmpty ? NEHotspotConfiguration(ssid: ssid)
                               : NEHotspotConfiguration(ssid: ssid, passphrase: pass, isWEP: false)
        cfg.joinOnce = false
        NEHotspotConfigurationManager.shared.apply(cfg) { error in
            let msg: String
            if let e = error as NSError? {
                if e.domain == NEHotspotConfigurationErrorDomain,
                   e.code == NEHotspotConfigurationError.alreadyAssociated.rawValue {
                    msg = "\(ssid) ağına zaten bağlı"
                } else if e.domain == NEHotspotConfigurationErrorDomain,
                          e.code == NEHotspotConfigurationError.userDenied.rawValue {
                    msg = "Katılma isteği reddedildi"
                } else if e.domain == NEHotspotConfigurationErrorDomain,
                          e.code == NEHotspotConfigurationError.invalidWPAPassphrase.rawValue {
                    msg = "Wi-Fi şifresi geçersiz (8–63 karakter)"
                } else {
                    msg = "Otomatik katılma olmadı (\(e.code)): \(e.localizedDescription). Ayarlar → Wi-Fi'den bağlanın."
                }
            } else {
                msg = "\(ssid) ağına katılındı"
            }
            DispatchQueue.main.async {
                lastResult = msg
                CameraLink.shared.log("Wi-Fi: " + msg)
                completion?(msg)
            }
        }
    }
}
