import Foundation
import AppIntents
import UIKit

private struct KargoIntentParcelSummary: Sendable {
    let nom: String
    let transporteur: String
    let statut: String
    let lieu: String
    let eta: String?
    let codeRetrait: String?
    let dateLimiteRetrait: Date?
}

private enum KargoIntentLoader {
    static func chargerColisLocaux() -> [Colis]? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let url = docs.appendingPathComponent("kargo_colis_v1.json")
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([Colis].self, from: data) else {
            return nil
        }
        return decoded
    }

    static func prochainColis() -> KargoIntentParcelSummary? {
        if let tous = chargerColisLocaux() {
            let actifs = tous.filter { $0.estActif }
            if let best = actifs.sorted(by: { a, b in
                let prioA = prioriteProchain(a)
                let prioB = prioriteProchain(b)
                if prioA != prioB { return prioA < prioB }
                let etaA = a.dateLivraisonPourCalendrier ?? .distantFuture
                let etaB = b.dateLivraisonPourCalendrier ?? .distantFuture
                if etaA != etaB { return etaA < etaB }
                return a.derniereMaj > b.derniereMaj
            }).first {
                return KargoIntentParcelSummary(
                    nom: best.nom,
                    transporteur: best.transporteur.nom,
                    statut: best.statut.libelle,
                    lieu: best.lieuExactAffiche,
                    eta: best.compteAReboursETA,
                    codeRetrait: best.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines),
                    dateLimiteRetrait: best.dateLimiteRetrait
                )
            }
        }

        let snap = WidgetSnapshot.charger()
        guard let item = snap.items.sorted(by: { a, b in
            let pA = prioriteSnapshot(a)
            let pB = prioriteSnapshot(b)
            if pA != pB { return pA < pB }
            return a.progression > b.progression
        }).first else {
            return nil
        }
        return KargoIntentParcelSummary(
            nom: item.nom,
            transporteur: item.transporteur,
            statut: item.statutLibelle,
            lieu: item.lieu,
            eta: item.eta.isEmpty ? nil : item.eta,
            codeRetrait: item.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines),
            dateLimiteRetrait: nil
        )
    }

    static func colisAvecCodeRetrait() -> KargoIntentParcelSummary? {
        if let tous = chargerColisLocaux() {
            let candidats = tous.filter {
                $0.estActif && !($0.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            }
            if let best = candidats.sorted(by: { a, b in
                let dA = a.dateLimiteRetrait ?? .distantFuture
                let dB = b.dateLimiteRetrait ?? .distantFuture
                if dA != dB { return dA < dB }
                let pA = (a.estEnPointRelais || a.statut == .outForDelivery) ? 0 : 1
                let pB = (b.estEnPointRelais || b.statut == .outForDelivery) ? 0 : 1
                if pA != pB { return pA < pB }
                return a.derniereMaj > b.derniereMaj
            }).first,
               let pin = best.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines), !pin.isEmpty {
                return KargoIntentParcelSummary(
                    nom: best.nom,
                    transporteur: best.transporteur.nom,
                    statut: best.statut.libelle,
                    lieu: best.lieuExactAffiche,
                    eta: best.compteAReboursETA,
                    codeRetrait: pin,
                    dateLimiteRetrait: best.dateLimiteRetrait
                )
            }
        }

        let snap = WidgetSnapshot.charger()
        guard let item = snap.items.first(where: { !($0.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }),
              let pin = item.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines), !pin.isEmpty else {
            return nil
        }
        return KargoIntentParcelSummary(
            nom: item.nom,
            transporteur: item.transporteur,
            statut: item.statutLibelle,
            lieu: item.lieu,
            eta: item.eta.isEmpty ? nil : item.eta,
            codeRetrait: pin,
            dateLimiteRetrait: nil
        )
    }

    private static func prioriteProchain(_ c: Colis) -> Int {
        if c.statut == .outForDelivery && c.aUnCodeRetrait { return 0 }
        if c.statut == .outForDelivery { return 1 }
        if c.aUnCodeRetrait || c.estEnPointRelais { return 2 }
        if c.statut == .exception { return 3 }
        if c.statut == .inTransit { return 4 }
        return 5
    }

    private static func prioriteSnapshot(_ item: WidgetColisItem) -> Int {
        let hasPin = !(item.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        if item.statut == .outForDelivery && hasPin { return 0 }
        if item.statut == .outForDelivery { return 1 }
        if hasPin { return 2 }
        if item.statut == .exception { return 3 }
        if item.statut == .inTransit { return 4 }
        return 5
    }
}

struct ProchainColisIntent: AppIntent {
    static let title: LocalizedStringResource = "Où est mon prochain colis ?"
    static let description = IntentDescription("Affiche et lit le statut, le lieu, l'ETA et le code de retrait de ton prochain colis Kargo.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let colis = KargoIntentLoader.prochainColis() else {
            return .result(dialog: "Tu n'as aucun colis actif en ce moment dans Kargo.")
        }

        var phrase = "\(colis.nom) avec \(colis.transporteur) est « \(colis.statut) »"
        if !colis.lieu.isEmpty {
            phrase += " à \(colis.lieu)"
        }
        phrase += "."

        if let eta = colis.eta, !eta.isEmpty {
            phrase += " Livraison estimée : \(eta)."
        }
        if let pin = colis.codeRetrait, !pin.isEmpty {
            phrase += " Code de retrait : \(pin)."
        }
        return .result(dialog: IntentDialog(stringLiteral: phrase))
    }
}

struct CopierCodeRetraitIntent: AppIntent {
    static let title: LocalizedStringResource = "Copier mon code de retrait"
    static let description = IntentDescription("Copie le code de retrait de ton prochain colis en point relais dans le presse-papiers.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let colis = KargoIntentLoader.colisAvecCodeRetrait(),
              let code = colis.codeRetrait, !code.isEmpty else {
            return .result(dialog: "Aucun code de retrait actif n'a été trouvé dans Kargo.")
        }

        UIPasteboard.general.string = code
        var phrase = "Code \(code) copié pour « \(colis.nom) »"
        if !colis.lieu.isEmpty {
            phrase += " (\(colis.lieu))"
        }
        phrase += "."
        if let deadline = colis.dateLimiteRetrait {
            let jour = deadline.formatted(.dateTime.day().month(.wide))
            phrase += " À retirer avant le \(jour)."
        }
        return .result(dialog: IntentDialog(stringLiteral: phrase))
    }
}

struct KargoShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ProchainColisIntent(),
            phrases: [
                "Où est mon prochain colis sur \(.applicationName)",
                "Prochain colis \(.applicationName)",
                "Où en est mon colis dans \(.applicationName)",
            ],
            shortTitle: "Prochain colis",
            systemImageName: "shippingbox.fill"
        )
        AppShortcut(
            intent: CopierCodeRetraitIntent(),
            phrases: [
                "Copier mon code de retrait dans \(.applicationName)",
                "Code de retrait \(.applicationName)",
                "Mon code point relais \(.applicationName)",
            ],
            shortTitle: "Code de retrait",
            systemImageName: "lock.open.fill"
        )
    }
}
