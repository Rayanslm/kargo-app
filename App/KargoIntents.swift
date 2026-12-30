import Foundation
import AppIntents
import UIKit

private struct KargoIntentParcelSummary: Sendable {
    let nom: String
    let transporteur: String
    let statut: String
    let lieu: String
    let adresseRelais: String?
    let eta: String?
    let codeRetrait: String?
    let dateLimiteRetrait: Date?
    let lat: Double?
    let lon: Double?
}

enum KargoIntentError: LocalizedError, CustomLocalizedStringResourceConvertible {
    case aucunPointRelais
    case urlInvalide

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .aucunPointRelais:
            return "Aucun colis actif avec un point relais, une adresse ou une position enregistrée n'a été trouvé dans Kargo."
        case .urlInvalide:
            return "Impossible d'ouvrir l'itinéraire dans Plans."
        }
    }

    var errorDescription: String? {
        switch self {
        case .aucunPointRelais:
            return "Aucun colis actif avec un point relais, une adresse ou une position enregistrée n'a été trouvé dans Kargo."
        case .urlInvalide:
            return "Impossible d'ouvrir l'itinéraire dans Plans."
        }
    }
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
                    statut: best.statutEffectif.libelle,
                    lieu: best.lieuExactAffiche,
                    adresseRelais: best.noteRelais,
                    eta: best.compteAReboursETA,
                    codeRetrait: best.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines),
                    dateLimiteRetrait: best.dateLimiteRetrait,
                    lat: best.coordonneeActuelle?.latitude,
                    lon: best.coordonneeActuelle?.longitude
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
            adresseRelais: item.relaisAdresse,
            eta: item.eta.isEmpty ? nil : item.eta,
            codeRetrait: item.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines),
            dateLimiteRetrait: nil,
            lat: nil,
            lon: nil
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
                let pA = (a.estEnPointRelais || a.statutEffectif == .outForDelivery) ? 0 : 1
                let pB = (b.estEnPointRelais || b.statutEffectif == .outForDelivery) ? 0 : 1
                if pA != pB { return pA < pB }
                return a.derniereMaj > b.derniereMaj
            }).first,
               let pin = best.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines), !pin.isEmpty {
                return KargoIntentParcelSummary(
                    nom: best.nom,
                    transporteur: best.transporteur.nom,
                    statut: best.statutEffectif.libelle,
                    lieu: best.lieuExactAffiche,
                    adresseRelais: best.noteRelais,
                    eta: best.compteAReboursETA,
                    codeRetrait: pin,
                    dateLimiteRetrait: best.dateLimiteRetrait,
                    lat: best.coordonneeActuelle?.latitude,
                    lon: best.coordonneeActuelle?.longitude
                )
            }
        }

        let snap = WidgetSnapshot.charger()
        guard let item = snap.meilleurItemAvecCodeRetrait,
              let pin = item.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines), !pin.isEmpty else {
            return nil
        }
        return KargoIntentParcelSummary(
            nom: item.nom,
            transporteur: item.transporteur,
            statut: item.statutLibelle,
            lieu: item.lieu,
            adresseRelais: item.relaisAdresse,
            eta: item.eta.isEmpty ? nil : item.eta,
            codeRetrait: pin,
            dateLimiteRetrait: nil,
            lat: nil,
            lon: nil
        )
    }

    static func colisPourItineraire() -> KargoIntentParcelSummary? {
        guard let tous = chargerColisLocaux() else { return nil }
        let candidats = tous.filter {
            $0.estActif && (
                $0.coordonneePointRelais != nil
                || $0.coordonneeActuelle != nil
                || !($0.noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            )
        }
        guard let best = candidats.sorted(by: { a, b in
            let rA = a.coordonneePointRelais != nil ? 0 : 1
            let rB = b.coordonneePointRelais != nil ? 0 : 1
            if rA != rB { return rA < rB }
            let pA = prioriteProchain(a)
            let pB = prioriteProchain(b)
            if pA != pB { return pA < pB }
            return a.derniereMaj > b.derniereMaj
        }).first else {
            return nil
        }
        let coord = best.coordonneePointRelais ?? best.coordonneeActuelle
        return KargoIntentParcelSummary(
            nom: best.nom,
            transporteur: best.transporteur.nom,
            statut: best.statut.libelle,
            lieu: best.lieuExactAffiche,
            adresseRelais: best.noteRelais,
            eta: best.compteAReboursETA,
            codeRetrait: best.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines),
            dateLimiteRetrait: best.dateLimiteRetrait,
            lat: coord?.latitude,
            lon: coord?.longitude
        )
    }

    private static func prioriteProchain(_ c: Colis) -> Int {
        if c.statutEffectif == .outForDelivery && c.aUnCodeRetrait { return 0 }
        if c.statutEffectif == .outForDelivery { return 1 }
        if c.aUnCodeRetrait || c.estEnPointRelais { return 2 }
        if c.statutEffectif == .exception { return 3 }
        if c.statutEffectif == .inTransit { return 4 }
        return 5
    }

    private static func prioriteSnapshot(_ item: WidgetColisItem) -> Int {
        let hasPin = !(item.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        if item.statut == StatutColis.readyForPickup || (item.statut == .outForDelivery && hasPin) { return 0 }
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

struct ETAProchainColisIntent: AppIntent {
    static let title: LocalizedStringResource = "Quand arrive mon prochain colis ?"
    static let description = IntentDescription("Annonce l'estimation de livraison du prochain colis actif dans Kargo.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let colis = KargoIntentLoader.prochainColis(),
              let eta = colis.eta?.trimmingCharacters(in: .whitespacesAndNewlines),
              !eta.isEmpty else {
            return .result(dialog: "Aucune estimation de livraison disponible pour le moment dans Kargo.")
        }
        return .result(dialog: IntentDialog(stringLiteral: "Pour « \\(colis.nom) », la livraison est estimée : \\(eta)."))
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
            let jour = deadline.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.wide))
            phrase += " À retirer avant le \(jour)."
        }
        return .result(dialog: IntentDialog(stringLiteral: phrase))
    }
}

enum ModeItineraireRelais: String, AppEnum {
    case pied, voiture
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mode de trajet"
    static let caseDisplayRepresentations: [ModeItineraireRelais: DisplayRepresentation] = [
        .pied: "À pied",
        .voiture: "En voiture"
    ]
}

struct ItineraireRelaisIntent: AppIntent {
    static let title: LocalizedStringResource = "Itinéraire vers mon point relais"
    static let description = IntentDescription("Ouvre l'itinéraire (à pied ou en voiture) dans Plans vers le point relais ou la dernière position de ton colis.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Mode", default: .pied)
    var mode: ModeItineraireRelais

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & OpensIntent {
        var nom = ""
        var lieu = ""
        var adresseRelais: String?
        var pin: String?
        var coord: (Double, Double)?
        if let c = KargoIntentLoader.colisPourItineraire() {
            nom = c.nom
            lieu = c.lieu
            adresseRelais = c.adresseRelais
            pin = c.codeRetrait
            if let lat = c.lat, let lon = c.lon { coord = (lat, lon) }
        } else if let it = WidgetSnapshot.charger().meilleurItemPourItineraire {
            nom = it.nom
            lieu = it.lieu
            adresseRelais = it.relaisAdresse
            pin = it.codeRetrait
            if let lat = it.relaisLatitude, let lon = it.relaisLongitude { coord = (lat, lon) }
        }
        let adresse = adresseRelais?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard coord != nil || !(adresse?.isEmpty ?? true) else {
            throw KargoIntentError.aucunPointRelais
        }
        var comps = URLComponents(string: "https://maps.apple.com/")
        let destination: String
        if let (lat, lon) = coord {
            destination = "\(lat),\(lon)"
        } else if let adresse, !adresse.isEmpty {
            destination = adresse
        } else {
            throw KargoIntentError.aucunPointRelais
        }
        var items = [
            URLQueryItem(name: "daddr", value: destination),
            URLQueryItem(name: "dirflg", value: mode == .pied ? "w" : "d")
        ]
        if !lieu.isEmpty { items.append(URLQueryItem(name: "q", value: lieu)) }
        comps?.queryItems = items
        guard let url = comps?.url else {
            throw KargoIntentError.urlInvalide
        }
        var phrase = "Itinéraire \(mode == .pied ? "à pied" : "en voiture") ouvert vers « \(nom) »"
        if !lieu.isEmpty { phrase += " (\(lieu))" }
        phrase += "."
        if let pin, !pin.isEmpty { phrase += " Code de retrait : \(pin)." }
        return .result(opensIntent: OpenURLIntent(url), dialog: IntentDialog(stringLiteral: phrase))
    }
}

struct ImporterEmailColisIntent: AppIntent {
    static let title: LocalizedStringResource = "Importer un e-mail de livraison"
    static let description = IntentDescription("Analyse le texte d'un e-mail (Apple Mail, Gmail ou SMS) via Kargo pour importer ou enrichir tes colis, codes PIN et photos de livraison.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Texte de l'e-mail")
    var texte: String?

    @Parameter(title: "Objet (optionnel)")
    var objet: String?

    @Parameter(title: "Expéditeur (optionnel)")
    var expediteur: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let sourceTexte = (texte?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ""
        guard !sourceTexte.isEmpty else {
            return .result(dialog: "Copie d'abord un e-mail de livraison ou passe son texte au raccourci Kargo.")
        }
        let propre = sourceTexte
        let candidats: [GmailParcelDTO]
        if let obj = objet?.trimmingCharacters(in: .whitespacesAndNewlines), !obj.isEmpty {
            candidats = GmailEmailParser.parseMessage(
                sender: expediteur ?? "",
                subject: obj,
                bodyText: propre,
                htmlBody: propre.contains("<a ") || propre.contains("<img ") ? propre : "",
                emailDate: Date(),
                permissiveForPaste: true
            )
        } else {
            candidats = GmailEmailParser.parsePastedText(propre)
        }

        guard !candidats.isEmpty else {
            return .result(dialog: "Aucun numéro de suivi reconnu dans cet e-mail.")
        }

        let store = KargoStore.shared
        let enrichis = await store.enrichirExistantsDepuisGmail(candidats)
        let nouveaux = candidats.filter { !store.estDejaSuivi($0.tracking_number) }
        let importes = nouveaux.isEmpty ? 0 : await store.importerColisGmail(nouveaux)

        if importes > 0 && enrichis > 0 {
            return .result(dialog: "\(importes) colis importé(s) et \(enrichis) colis enrichi(s) dans Kargo.")
        } else if importes > 0 {
            let resume = nouveaux.prefix(2).map { "\($0.carrier_name) (\($0.tracking_number))" }.joined(separator: ", ")
            return .result(dialog: IntentDialog(stringLiteral: "\(importes) colis ajouté(s) dans Kargo : \(resume)."))
        } else if enrichis > 0 {
            return .result(dialog: "\(enrichis) colis existant(s) mis à jour (PIN / point relais / photo) dans Kargo.")
        } else {
            return .result(dialog: "Ce(s) \(candidats.count) colis étai(en)t déjà suivi(s) et à jour dans Kargo.")
        }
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
            intent: ETAProchainColisIntent(),
            phrases: [
                "Quand arrive mon prochain colis sur \\(.applicationName)",
                "Mon ETA colis dans \\(.applicationName)",
                "Estimation de livraison avec \\(.applicationName)",
            ],
            shortTitle: "ETA colis",
            systemImageName: "clock.fill"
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
        AppShortcut(
            intent: ItineraireRelaisIntent(),
            phrases: [
                "Itinéraire vers mon point relais dans \(.applicationName)",
                "Itinéraire point relais \(.applicationName)",
                "Guide-moi vers mon colis dans \(.applicationName)",
            ],
            shortTitle: "Itinéraire relais",
            systemImageName: "map.fill"
        )
        AppShortcut(
            intent: ImporterEmailColisIntent(),
            phrases: [
                "Importer un e-mail dans \(.applicationName)",
                "Scanner un e-mail de colis avec \(.applicationName)",
            ],
            shortTitle: "Importer e-mail",
            systemImageName: "envelope.badge.fill"
        )
    }
}
