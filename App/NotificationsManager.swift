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
        let statut = colis.statutEffectif
        guard enabled, ancienStatut != statut else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(colis.nom) · \(statut.libelle)"
        let lieu = colis.lieuExactAffiche
        content.body = "\(colis.transporteur.nom) — \(lieu)"
        content.sound = .default
        content.userInfo = ["colisId": colis.id.uuidString]

        let req = UNNotificationRequest(
            identifier: "kargo-status-\(colis.id.uuidString)-\(statut.rawValue)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 0.8, repeats: false)
        )
        UNUserNotificationCenter.current().add(req)
    }

    func notifierProximiteRelais(colis: Colis) async {
        let enabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        guard enabled, colis.estDisponibleRetrait, !colis.archive else { return }
        let content = UNMutableNotificationContent()
        content.title = "Point relais à proximité · \(colis.nom)"
        content.body = colis.noteRelais ?? "Tu approches du point de retrait de \(colis.transporteur.nom). Pense à prendre ton code."
        content.sound = .default
        content.userInfo = ["colisId": colis.id.uuidString]
        let request = UNNotificationRequest(
            identifier: "kargo-proximity-\(colis.id.uuidString)-\(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    func programmerAlerteBlocage(colis: Colis) async {
        let centre = UNUserNotificationCenter.current()
        let identifier = "kargo-stalled-\(colis.id.uuidString)"
        centre.removePendingNotificationRequests(withIdentifiers: [identifier])
        let active = UserDefaults.standard.object(forKey: "kargo_alertes_blocage_v1") as? Bool ?? true
        let notificationsActives = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        guard active, notificationsActives, !colis.archive, !colis.estDemo, colis.estActif, !colis.estDisponibleRetrait else { return }
        let dernierMouvement = colis.dernierEvenement?.date ?? colis.derniereMaj
        let echeance = dernierMouvement.addingTimeInterval(72 * 3600)
        let token = String(Int(dernierMouvement.timeIntervalSince1970))
        let marker = "kargo-stalled-sent-\(colis.id.uuidString)"
        if echeance <= Date(), UserDefaults.standard.string(forKey: marker) == token { return }
        let content = UNMutableNotificationContent()
        content.title = "Colis sans nouveau scan · \(colis.nom)"
        content.body = "Aucun événement depuis 3 jours (\(colis.transporteur.nom)). Vérifie le suivi ou contacte le transporteur."
        content.sound = .default
        content.userInfo = ["colisId": colis.id.uuidString]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, echeance.timeIntervalSinceNow), repeats: false)
        do {
            try await centre.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            if echeance <= Date() { UserDefaults.standard.set(token, forKey: marker) }
        } catch { }
    }

    func notifierDecalageIA(colis: Colis, libelle: String, iso: String) {
        let enabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        guard enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Livraison décalée · \(colis.nom)"
        let prefix = libelle.lowercased().hasPrefix("le ") || libelle.lowercased().hasPrefix("aujourd") || libelle.lowercased().hasPrefix("demain") ? "" : "le "
        content.body = "Kargo estime désormais une arrivée \(prefix)\(libelle) (\(colis.transporteur.nom))."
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
        let centre = UNUserNotificationCenter.current()
        let prefixe = "kargo-pickup-\(colis.id.uuidString)"
        let ids = ["\(prefixe)-j2", "\(prefixe)-dernier-jour"]
        centre.removePendingNotificationRequests(withIdentifiers: ids)

        guard colis.rappelRetraitActif,
              let deadline = colis.dateLimiteRetrait,
              !colis.archive,
              colis.statutEffectif != .delivered else {
            return nil
        }
        let ok = await demanderAutorisation()
        guard ok else {
            return "Autorise les notifications pour programmer les rappels."
        }

        let cal = Calendar.current
        let now = Date()
        let jMoins2 = cal.date(byAdding: .day, value: -2, to: cal.startOfDay(for: deadline))
            .flatMap { cal.date(bySettingHour: 10, minute: 0, second: 0, of: $0) }
        let dernierJour = cal.date(bySettingHour: 9, minute: 0, second: 0, of: deadline)

        let pin = colis.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let relais = colis.noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var details: [String] = []
        if !pin.isEmpty {
            details.append(KargoReglagesPartages.masquerPinVerrouille ? "Code masqué (ouvre Kargo)" : "Code : \(pin)")
        }
        if !relais.isEmpty { details.append(relais) }
        let suffix = details.isEmpty ? "Pense à le récupérer avant le retour expéditeur." : details.joined(separator: " · ")

        var programmes = 0
        for (date, id, titre) in [
            (jMoins2, ids[0], "Plus que 2 jours pour retirer · \(colis.nom)"),
            (dernierJour, ids[1], "Dernier jour pour retirer · \(colis.nom)")
        ] {
            guard let date, date > now else { continue }
            let content = UNMutableNotificationContent()
            content.title = titre
            content.body = "\(colis.transporteur.nom) — \(suffix)"
            content.sound = .default
            content.userInfo = ["colisId": colis.id.uuidString]
            let components = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let request = UNNotificationRequest(
                identifier: id,
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
            do {
                try await centre.add(request)
                programmes += 1
            } catch {
                return "Rappel impossible : \(error.localizedDescription)"
            }
        }

        guard programmes > 0 else {
            return "Date limite déjà passée — aucun rappel programmé."
        }
        return programmes == 2
            ? "Deux rappels programmés : J-2 à 10 h et le dernier jour à 9 h."
            : "Un rappel programmé : l'autre échéance est déjà passée."
    }

    func annulerRappelRetrait(colisId: UUID) {
        let prefixe = "kargo-pickup-\(colisId.uuidString)"
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["\(prefixe)-j2", "\(prefixe)-dernier-jour"])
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
