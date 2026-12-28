import SwiftUI
import WatchKit

@main
struct KargoWatchApp: App {
    @WKExtensionDelegateAdaptor(ExtensionDelegate.self) private var extensionDelegate

    var body: some Scene {
        WindowGroup {
            KargoWatchHomeView()
        }
    }
}
