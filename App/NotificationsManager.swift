import Foundation
import UserNotifications

@MainActor
final class NotificationsManager {
    static let shared = NotificationsManager()
    static let enabledKey = "kargo_notifs_enabled_v1"
    static let customsAlertsEnabledKey = "kargo_alert_customs_enabled_v1"
    static let stagnationAlertsEnabledKey = "kargo_alert_stagnation_enabled_v1"
    private static let blockedEpisodesKey = "kargo_blocked_episodes_v1"

    private init() {}

    func statutAutorisation() async -> UNAuthorizationStatus {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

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

    @discardableResult
    func evaluerAlertesBlocage(colis liste: [Colis], synchroReussie: Bool = true, now: Date = Date()) -> [UUID: String?] {
        let douaneActive = UserDefaults.standard.object(forKey: Self.customsAlertsEnabledKey) as? Bool ?? true
        let sansMouvementActif = UserDefaults.standard.object(forKey: Self.stagnationAlertsEnabledKey) as? Bool ?? true

        let stored = UserDefaults.standard.dictionary(forKey: Self.blockedEpisodesKey) as? [String: String] ?? [:]
        var tracker = BlocageNotificationTracker(episodesNotifies: stored)
        let nouvelles = tracker.evaluer(
            colis: liste,
            now: now,
            douaneActive: douaneActive,
            sansMouvementActif: sansMouvementActif,
            synchroReussie: synchroReussie
        )
        UserDefaults.standard.set(tracker.episodesNotifies, forKey: Self.blockedEpisodesKey)

        var misesAJour: [UUID: String?] = [:]
        for colis in liste where !colis.estDemo {
            let episodeCourant = tracker.episodesNotifies[colis.id.uuidString]
            if colis.episodeBlocageNotifie != episodeCourant {
                misesAJour[colis.id] = episodeCourant
            }
        }

        for (colis, alerte) in nouvelles {
            let (titre, corps) = alerte.notificationContenu(nomColis: colis.nom)
            let content = UNMutableNotificationContent()
            content.title = titre
            content.body = corps
            content.sound = .default
            content.interruptionLevel = .active
            content.userInfo = ["colisId": colis.id.uuidString]

            let safeKey = alerte.episodeKey.replacingOccurrences(of: "|", with: "-")
            let req = UNNotificationRequest(
                identifier: "kargo-blocage-\(colis.id.uuidString)-\(safeKey)",
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1.0, repeats: false)
            )
            UNUserNotificationCenter.current().add(req)
        }
        return misesAJour
    }

    func notifierDecalageIA(colis: Colis, libelle: String, iso: String) {
        let enabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        guard enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Livraison décalée · \(colis.nom)"
        content.body = "Gemini estime désormais une arrivée \(libelle.lowercased().hasPrefix("le ") ? "" : "le ")\(libelle) (\(colis.transporteur.nom))."
        content.sound = .default
        content.userInfo = ["colisId": colis.id.uuidString]
        let req = UNNotificationRequest(
            identifier: "kargo-ia-decalage-\(colis.id.uuidString)-\(iso)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        )
        UNUserNotificationCenter.current().add(req)
    }

    func programmerRappelRetrait(colis: Colis) async -> String? {
        let notifId = "kargo-pickup-\(colis.id.uuidString)"
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notifId])

        guard colis.rappelRetraitActif, let deadline = colis.dateLimiteRetrait, !colis.archive, colis.statut != .delivered else {
            return nil
        }
        let ok = await demanderAutorisation()
        guard ok else {
            return "Autorise les notifications pour programmer le rappel."
        }

        let cal = Calendar.current
        let now = Date()
        let veille = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: deadline))
            .flatMap { cal.date(bySettingHour: 18, minute: 0, second: 0, of: $0) }
        let matin = cal.date(bySettingHour: 9, minute: 0, second: 0, of: deadline)

        let triggerDate: Date?
        if let v = veille, v > now {
            triggerDate = v
        } else if let m = matin, m > now {
            triggerDate = m
        } else {
            return "Date limite déjà passée — aucun rappel programmé."
        }

        guard let target = triggerDate else { return nil }
        let content = UNMutableNotificationContent()
        content.title = "Rappel retrait · \(colis.nom)"
        let pin = colis.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let relais = colis.noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var details: [String] = []
        if !pin.isEmpty {
            if KargoReglagesPartages.masquerPinVerrouille {
                details.append("Code masqué (ouvre Kargo)")
            } else {
                details.append("Code : \(pin)")
            }
        }
        if !relais.isEmpty { details.append(relais) }
        let suffix = details.isEmpty ? "Pense à le récupérer avant le retour expéditeur." : details.joined(separator: " · ")
        content.body = "\(colis.transporteur.nom) — \(suffix)"
        content.sound = .default
        content.userInfo = ["colisId": colis.id.uuidString]

        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: target)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let req = UNNotificationRequest(identifier: notifId, content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(req)
            return "Rappel programmé le \(target.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated).hour().minute()))."
        } catch {
            return "Rappel impossible : \(error.localizedDescription)"
        }
    }

    func annulerRappelRetrait(colisId: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["kargo-pickup-\(colisId.uuidString)"])
    }

    func programmerRappelRetractation(colis: Colis) async -> String? {
        let notifId = "kargo-retractation-\(colis.id.uuidString)"
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notifId])

        guard colis.rappelRetractationActif, !colis.estRetour, let deadline = colis.dateLimiteRetractation else {
            return nil
        }
        let ok = await demanderAutorisation()
        guard ok else {
            return "Autorise les notifications pour programmer le rappel."
        }

        let cal = Calendar.current
        let now = Date()
        let jMoins2 = cal.date(byAdding: .day, value: -2, to: cal.startOfDay(for: deadline))
            .flatMap { cal.date(bySettingHour: 10, minute: 0, second: 0, of: $0) }
        let matinLimite = cal.date(bySettingHour: 9, minute: 0, second: 0, of: deadline)

        let target: Date
        if let j2 = jMoins2, j2 > now {
            target = j2
        } else if let ml = matinLimite, ml > now {
            target = ml
        } else {
            return "Délai de rétractation presque écoulé — aucun rappel programmé."
        }

        let content = UNMutableNotificationContent()
        content.title = "Rétractation · \(colis.nom)"
        let jourStr = deadline.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.wide))
        content.body = "Fin du délai légal de 14 jours le \(jourStr) (\(colis.marchand)). Pense à initier un retour si besoin."
        content.sound = .default
        content.userInfo = ["colisId": colis.id.uuidString]

        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: target)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let req = UNNotificationRequest(identifier: notifId, content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(req)
            return "Rappel rétractation programmé le \(target.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated).hour().minute()))."
        } catch {
            return "Rappel impossible : \(error.localizedDescription)"
        }
    }

    func annulerRappelRetractation(colisId: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["kargo-retractation-\(colisId.uuidString)"])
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
