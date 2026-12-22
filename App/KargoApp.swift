import SwiftUI
import UserNotifications

final class KargoAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

@main
struct KargoApp: App {
    @UIApplicationDelegateAdaptor(KargoAppDelegate.self) private var delegate
    @State private var store = KargoStore()
    @AppStorage(KargoAccent.key) private var accentRaw = KargoAccent.cobalt.rawValue

    private var accent: KargoAccent {
        KargoAccent(rawValue: accentRaw) ?? .cobalt
    }

    var body: some Scene {
        WindowGroup {
            RacineView()
                .environment(store)
                .tint(accent.couleur)
                .task {
                    await store.verifierServeur()
                }
                .onOpenURL { url in
                    guard url.scheme == "kargo", url.host == "colis" else { return }
                    let idStr = url.lastPathComponent
                    if let uuid = UUID(uuidString: idStr) {
                        store.colisSelectionnePourDetail = uuid
                    }
                }
        }
    }
}
