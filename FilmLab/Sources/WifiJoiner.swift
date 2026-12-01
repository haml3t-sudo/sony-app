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
    /// `force` (the Settings button) also removes this app's saved entry first, so iOS is asked
    /// to switch again even if the device is currently on another Wi-Fi network.
    static func joinIfNeeded(force: Bool = false, completion: ((String) -> Void)? = nil) {
        let s = AppSettings.shared
        let ssid = s.cameraSSID.trimmingCharacters(in: .whitespaces)
        guard !ssid.isEmpty else { completion?("Kamera Wi-Fi adı girilmemiş"); return }
        guard force || Date().timeIntervalSince(lastAttempt) > 20 else { return }
        lastAttempt = Date()
        join(ssid: ssid, passphrase: s.cameraPass, replacing: force, completion: completion)
    }

    /// A successful result only means iOS accepted the configuration, **not** that the device joined
    /// (Apple's documentation for `apply`). The PTP/IP session is the proof of a working link.
    static func join(ssid: String, passphrase pass: String, replacing: Bool, completion: ((String) -> Void)? = nil) {
        let cfg = pass.isEmpty ? NEHotspotConfiguration(ssid: ssid)
                               : NEHotspotConfiguration(ssid: ssid, passphrase: pass, isWEP: false)
        cfg.joinOnce = false
        let apply = {
            NEHotspotConfigurationManager.shared.apply(cfg) { error in
                let msg = describe(error as NSError?)
                DispatchQueue.main.async {
                    lastResult = msg
                    CameraLink.shared.log("Wi-Fi: " + msg)
                    completion?(msg)
                }
            }
        }
        if replacing {
            NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: ssid)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: apply)
        } else {
            apply()
        }
    }

    private static func describe(_ error: NSError?) -> String {
        guard let e = error else {
            return "Ağ ayarı kabul edildi; bağlantı henüz doğrulanmadı (üstteki nokta yeşil olunca bağlıdır)"
        }
        if e.domain == NEHotspotConfigurationErrorDomain {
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
