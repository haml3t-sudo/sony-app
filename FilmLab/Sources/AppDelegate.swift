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
        return true
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        // iOS suspends sockets in the background → restart receivers whenever we come back.
        FTPServer.shared.start()
        PeerShare.shared.start()
        application.isIdleTimerDisabled = true   // keep screen on while waiting for camera photos
    }

    func applicationWillResignActive(_ application: UIApplication) {
        application.isIdleTimerDisabled = false
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        FTPServer.shared.stop()
        PeerShare.shared.stop()
    }
}
