import UIKit

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.backgroundColor = Theme.bg
        w.tintColor = Theme.accent
        w.rootViewController = EditorViewController()
        w.makeKeyAndVisible()
        window = w
        BLEDiag.shared.resumeIfEnabled()   // also runs when iOS relaunches us for a Bluetooth event
        return true
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        if LockedTransferDiagnostic.shared.isRunning { LockedTransferDiagnostic.shared.cancel() }
        // iOS suspends sockets in the background → restart receivers whenever we come back.
        if AppSettings.shared.cameraEnabled {
            CameraLink.shared.start()
        }
        BLEDiag.shared.becameActive()
        PeerShare.shared.start()
        application.isIdleTimerDisabled = true   // keep screen on: iOS drops the camera link when the screen locks
    }

    func applicationWillResignActive(_ application: UIApplication) {
        application.isIdleTimerDisabled = false
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        CameraLink.shared.stop()
        LockedTransferDiagnostic.shared.enteredBackground()
        PeerShare.shared.stop()
    }
}
