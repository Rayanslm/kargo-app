import Foundation
import UserNotifications

/// Gère ce que tvOS autorise réellement via UserNotifications :
/// uniquement le badge numérique sur l'icône de l'app (pas de bannières ni de sons sur tvOS).
@MainActor
final class TVBadgeManager: ObservableObject {
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var currentBadgeCount: Int = 0

    func refreshStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    func requestBadgeAuthorization() async -> Bool {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.badge])
            await refreshStatus()
            return granted
        } catch {
            await refreshStatus()
            return false
        }
    }

    func updateBadge(count: Int) async {
        let clamped = max(0, count)
        currentBadgeCount = clamped
        guard authorizationStatus == .authorized else { return }
        try? await UNUserNotificationCenter.current().setBadgeCount(clamped)
    }
}
