import Foundation
import UserNotifications

@MainActor
final class NotificationsManager {
    static let shared = NotificationsManager()
    static let enabledKey = "kargo_notifs_enabled_v1"

    private init() {}

    func demanderAutorisation() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    func notifierChangementStatut(colis: Colis, ancienStatut: StatutColis) {
        let enabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        guard enabled, ancienStatut != colis.statut else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(colis.nom) · \(colis.statut.libelle)"
        let lieu = colis.lieuActuel.isEmpty ? colis.transporteur.nom : colis.lieuActuel
        content.body = "\(colis.transporteur.nom) — \(lieu)"
        content.sound = .default
        content.userInfo = ["colisId": colis.id.uuidString]

        let req = UNNotificationRequest(
            identifier: "kargo-status-\(colis.id.uuidString)-\(colis.statut.rawValue)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 0.8, repeats: false)
        )
        UNUserNotificationCenter.current().add(req)
    }

    func envoyerTestNotification() async -> String {
        let ok = await demanderAutorisation()
        guard ok else {
            return "Autorise les notifications dans Réglages iOS › Kargo."
        }
        let content = UNMutableNotificationContent()
        content.title = "Kargo · En cours de livraison"
        content.body = "Chronopost — Ton colis « Coque MagSafe » arrive aujourd'hui avant 18h."
        content.sound = .default

        let req = UNNotificationRequest(
            identifier: "kargo-test-\(UUID().uuidString)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        )
        do {
            try await UNUserNotificationCenter.current().add(req)
            return "Notification programmée dans 3 secondes — verrouille ton écran pour la voir !"
        } catch {
            return "Impossible d'envoyer le test : \(error.localizedDescription)"
        }
    }
}
