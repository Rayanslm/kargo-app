import SwiftUI
import BackgroundTasks

@main
struct KargoTVApp: App {
    @StateObject private var store = TVStore()

    private let initialScreen: TVScreenRoute?

    init() {
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "--tv-screen"), idx + 1 < args.count {
            self.initialScreen = TVScreenRoute(rawValue: args[idx + 1])
        } else if args.contains("--tv-demo") {
            self.initialScreen = .accueil
        } else {
            self.initialScreen = nil
        }
        Self.registerBackgroundRefresh()
    }

    var body: some Scene {
        WindowGroup {
            TVRootView(store: store, initialScreen: initialScreen)
        }
    }

    private static func registerBackgroundRefresh() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: "com.rayanslm.kargo.tv.refresh",
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let work = Task {
                let store = await MainActor.run { TVStore() }
                await store.syncFromServer()
                refreshTask.setTaskCompleted(success: !Task.isCancelled)
            }
            refreshTask.expirationHandler = {
                work.cancel()
                refreshTask.setTaskCompleted(success: false)
            }
        }
    }
}
