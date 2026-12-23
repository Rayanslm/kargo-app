import Foundation
import CoreLocation
import SwiftUI

enum StatutColis: String, Codable, CaseIterable, Hashable {
    case ordered
    case shipped
    case inTransit = "in_transit"
    case outForDelivery = "out_for_delivery"
    case delivered
    case exception

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = StatutColis(rawValue: raw) ?? .inTransit
    }

    var libelle: String {
        switch self {
        case .ordered: return "Commandé"
        case .shipped: return "Expédié"
        case .inTransit: return "En transit"
        case .outForDelivery: return "En livraison"
        case .delivered: return "Livré"
        case .exception: return "Incident"
        }
    }

    var libelleCourt: String {
        switch self {
        case .ordered: return "Cmd"
        case .shipped: return "Expédié"
        case .inTransit: return "Transit"
        case .outForDelivery: return "Livreur"
        case .delivered: return "Livré"
        case .exception: return "Alerte"
        }
    }

    var symbole: String {
        switch self {
        case .ordered: return "receipt"
        case .shipped: return "shippingbox.fill"
        case .inTransit: return "box.truck.fill"
        case .outForDelivery: return "bicycle"
        case .delivered: return "checkmark.seal.fill"
        case .exception: return "exclamationmark.triangle.fill"
        }
    }

    var etapeIndex: Int {
        switch self {
        case .ordered: return 0
        case .shipped: return 1
        case .inTransit: return 2
        case .outForDelivery: return 3
        case .delivered: return 4
        case .exception: return 2
        }
    }

    var progressionDefaut: Double {
        switch self {
        case .ordered: return 0.14
        case .shipped: return 0.32
        case .inTransit: return 0.58
        case .outForDelivery: return 0.85
        case .delivered: return 1.0
        case .exception: return 0.55
        }
    }

    var couleur: Color {
        switch self {
        case .ordered:
            return Color(red: 0.39, green: 0.45, blue: 0.55)
        case .shipped:
            return Color(red: 0.15, green: 0.39, blue: 0.92)
        case .inTransit:
            return Color(red: 0.85, green: 0.47, blue: 0.02)
        case .outForDelivery:
            return Color(red: 0.05, green: 0.65, blue: 0.91)
        case .delivered:
            return Color(red: 0.06, green: 0.73, blue: 0.51)
        case .exception:
            return Color(red: 0.88, green: 0.11, blue: 0.28)
        }
    }
}

struct EtapeColis: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var date: Date
    var titre: String
    var detail: String
    var lieu: String
    var statut: StatutColis
    var latitude: Double?
    var longitude: Double?

    var coordonnee: CLLocationCoordinate2D? {
        guard let lat = latitude, let lon = longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}

struct Colis: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var numeroSuivi: String
    var nom: String
    var marchand: String
    var transporteurId: String
    var statut: StatutColis
    var progression: Double
    var etaTexte: String?
    var lieuActuel: String
    var latitude: Double?
    var longitude: Double?
    var etapes: [EtapeColis]
    var urlSuivi: String?
    var sourceEmail: Bool = false
    var estDemo: Bool = false
    var archive: Bool = false
    var dateAjout: Date = Date()
    var derniereMaj: Date = Date()
    var noteServeur: String?
    var codeRetrait: String?
    var noteRelais: String?
    var pickupLat: Double?
    var pickupLon: Double?
    var dateLimiteRetrait: Date?
    var rappelRetraitActif: Bool = false
    var dateLivraisonEstimee: Date?
    var estRetour: Bool = false
    var colisOrigineId: UUID? = nil
    var preuveDepotFichier: String? = nil
    var dateLivraison: Date? = nil
    var rappelRetractationActif: Bool = false
    var episodeBlocageNotifie: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, numeroSuivi, nom, marchand, transporteurId, statut, progression
        case etaTexte, lieuActuel, latitude, longitude, etapes, urlSuivi
        case sourceEmail, estDemo, archive, dateAjout, derniereMaj, noteServeur
        case codeRetrait, noteRelais, pickupLat, pickupLon, dateLimiteRetrait, rappelRetraitActif, dateLivraisonEstimee
        case estRetour, colisOrigineId, preuveDepotFichier, dateLivraison, rappelRetractationActif, episodeBlocageNotifie
    }

    init(
        id: UUID = UUID(),
        numeroSuivi: String,
        nom: String,
        marchand: String,
        transporteurId: String,
        statut: StatutColis,
        progression: Double,
        etaTexte: String? = nil,
        lieuActuel: String,
        latitude: Double? = nil,
        longitude: Double? = nil,
        etapes: [EtapeColis],
        urlSuivi: String? = nil,
        sourceEmail: Bool = false,
        estDemo: Bool = false,
        archive: Bool = false,
        dateAjout: Date = Date(),
        derniereMaj: Date = Date(),
        noteServeur: String? = nil,
        codeRetrait: String? = nil,
        noteRelais: String? = nil,
        pickupLat: Double? = nil,
        pickupLon: Double? = nil,
        dateLimiteRetrait: Date? = nil,
        rappelRetraitActif: Bool = false,
        dateLivraisonEstimee: Date? = nil,
        estRetour: Bool = false,
        colisOrigineId: UUID? = nil,
        preuveDepotFichier: String? = nil,
        dateLivraison: Date? = nil,
        rappelRetractationActif: Bool = false,
        episodeBlocageNotifie: String? = nil
    ) {
        self.id = id
        self.numeroSuivi = numeroSuivi
        self.nom = nom
        self.marchand = marchand
        self.transporteurId = transporteurId
        self.statut = statut
        self.progression = progression
        self.etaTexte = etaTexte
        self.lieuActuel = lieuActuel
        self.latitude = latitude
        self.longitude = longitude
        self.etapes = etapes
        self.urlSuivi = urlSuivi
        self.sourceEmail = sourceEmail
        self.estDemo = estDemo
        self.archive = archive
        self.dateAjout = dateAjout
        self.derniereMaj = derniereMaj
        self.noteServeur = noteServeur
        self.codeRetrait = codeRetrait
        self.noteRelais = noteRelais
        self.pickupLat = pickupLat
        self.pickupLon = pickupLon
        self.dateLimiteRetrait = dateLimiteRetrait
        self.rappelRetraitActif = rappelRetraitActif
        self.dateLivraisonEstimee = dateLivraisonEstimee
        self.estRetour = estRetour
        self.colisOrigineId = colisOrigineId
        self.preuveDepotFichier = preuveDepotFichier
        self.dateLivraison = dateLivraison
        self.rappelRetractationActif = rappelRetractationActif
        self.episodeBlocageNotifie = episodeBlocageNotifie
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        numeroSuivi = try c.decode(String.self, forKey: .numeroSuivi)
        nom = try c.decode(String.self, forKey: .nom)
        marchand = try c.decode(String.self, forKey: .marchand)
        transporteurId = try c.decode(String.self, forKey: .transporteurId)
        statut = try c.decode(StatutColis.self, forKey: .statut)
        progression = try c.decode(Double.self, forKey: .progression)
        etaTexte = try c.decodeIfPresent(String.self, forKey: .etaTexte)
        lieuActuel = try c.decodeIfPresent(String.self, forKey: .lieuActuel) ?? ""
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        etapes = try c.decodeIfPresent([EtapeColis].self, forKey: .etapes) ?? []
        urlSuivi = try c.decodeIfPresent(String.self, forKey: .urlSuivi)
        sourceEmail = try c.decodeIfPresent(Bool.self, forKey: .sourceEmail) ?? false
        estDemo = try c.decodeIfPresent(Bool.self, forKey: .estDemo) ?? false
        archive = try c.decodeIfPresent(Bool.self, forKey: .archive) ?? false
        dateAjout = try c.decodeIfPresent(Date.self, forKey: .dateAjout) ?? Date()
        derniereMaj = try c.decodeIfPresent(Date.self, forKey: .derniereMaj) ?? Date()
        noteServeur = try c.decodeIfPresent(String.self, forKey: .noteServeur)
        codeRetrait = try c.decodeIfPresent(String.self, forKey: .codeRetrait)
        noteRelais = try c.decodeIfPresent(String.self, forKey: .noteRelais)
        pickupLat = try c.decodeIfPresent(Double.self, forKey: .pickupLat)
        pickupLon = try c.decodeIfPresent(Double.self, forKey: .pickupLon)
        dateLimiteRetrait = try c.decodeIfPresent(Date.self, forKey: .dateLimiteRetrait)
        rappelRetraitActif = try c.decodeIfPresent(Bool.self, forKey: .rappelRetraitActif) ?? false
        dateLivraisonEstimee = try c.decodeIfPresent(Date.self, forKey: .dateLivraisonEstimee)
        estRetour = try c.decodeIfPresent(Bool.self, forKey: .estRetour) ?? false
        colisOrigineId = try c.decodeIfPresent(UUID.self, forKey: .colisOrigineId)
        preuveDepotFichier = try c.decodeIfPresent(String.self, forKey: .preuveDepotFichier)
        dateLivraison = try c.decodeIfPresent(Date.self, forKey: .dateLivraison)
        rappelRetractationActif = try c.decodeIfPresent(Bool.self, forKey: .rappelRetractationActif) ?? false
        episodeBlocageNotifie = try c.decodeIfPresent(String.self, forKey: .episodeBlocageNotifie)
    }

    var transporteur: Transporteur {
        Transporteur.trouver(transporteurId)
    }

    var urlOfficielle: URL? {
        let candidate: URL?
        if let u = urlSuivi, let parsed = URL(string: u) {
            candidate = parsed
        } else {
            candidate = transporteur.url(pour: numeroSuivi)
        }
        guard let url = candidate,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    /// URL de suivi officielle du transporteur uniquement (jamais un lien extrait d'un e-mail).
    var urlSuiviTransporteurOfficiel: URL? {
        guard transporteur.id != "other",
              !numeroSuivi.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = transporteur.url(pour: numeroSuivi),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    var alerteBlocage: AlerteBlocageColis? {
        BlocageColis.detecter(colis: self)
    }

    var coordonneePointRelais: CLLocationCoordinate2D? {
        guard let lat = pickupLat, let lon = pickupLon else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var estEnPointRelais: Bool {
        aUnCodeRetrait || !(noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    /// Position la plus précise du colis : privilégie le point relais géocodé s'il est disponible en relais ou sans étape GPS.
    var coordonneeActuelle: CLLocationCoordinate2D? {
        if let relay = coordonneePointRelais, (statut == .outForDelivery || aUnCodeRetrait || (latitude == nil && longitude == nil)) {
            return relay
        }
        if let lat = latitude, let lon = longitude {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        if let etapeCoord = etapes.sorted(by: { $0.date > $1.date }).first(where: { $0.coordonnee != nil })?.coordonnee {
            return etapeCoord
        }
        return coordonneePointRelais
    }

    var lieuExactAffiche: String {
        if let relay = coordonneePointRelais,
           (statut == .outForDelivery || aUnCodeRetrait || (latitude == nil && longitude == nil)),
           let note = noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            _ = relay
            return note
        }
        if !lieuActuel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return lieuActuel
        }
        if let note = noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            return note
        }
        return transporteur.nom
    }

    var dateDernierePosition: Date {
        if let last = etapes.sorted(by: { $0.date > $1.date }).first(where: { $0.coordonnee != nil })?.date {
            return max(last, derniereMaj)
        }
        return derniereMaj
    }

    /// Coordonnées ordonnées chronologiquement (départ → arrivée → point relais éventuel) pour tracer la polyline.
    var itineraire: [CLLocationCoordinate2D] {
        var ordonnes = etapes.sorted { $0.date < $1.date }.compactMap { $0.coordonnee }
        if let relay = coordonneePointRelais {
            ordonnes.append(relay)
        }
        var uniques: [CLLocationCoordinate2D] = []
        for pt in ordonnes {
            if let last = uniques.last,
               abs(last.latitude - pt.latitude) < 0.002 && abs(last.longitude - pt.longitude) < 0.002 {
                continue
            }
            uniques.append(pt)
        }
        return uniques
    }

    var estActif: Bool {
        !archive && statut != .delivered
    }

    var dateLivraisonPourCalendrier: Date? {
        if let dateLivraisonEstimee { return dateLivraisonEstimee }
        guard let texte = etaTexte?.trimmingCharacters(in: .whitespacesAndNewlines), !texte.isEmpty else {
            return nil
        }
        let lower = texte.lowercased()
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        if lower.contains("aujourd") {
            return cal.date(bySettingHour: 14, minute: 0, second: 0, of: today)
        }
        if lower.contains("demain") {
            return cal.date(byAdding: .day, value: 1, to: today).flatMap {
                cal.date(bySettingHour: 14, minute: 0, second: 0, of: $0)
            }
        }
        if let range = lower.range(of: "dans\\s+(\\d+)", options: .regularExpression) {
            let digits = lower[range].filter(\.isNumber)
            if let days = Int(digits) {
                return cal.date(byAdding: .day, value: days, to: today).flatMap {
                    cal.date(bySettingHour: 14, minute: 0, second: 0, of: $0)
                }
            }
        }
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: texte) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "fr_FR")
        for fmt in ["yyyy-MM-dd", "dd/MM/yyyy", "dd MMM yyyy"] {
            df.dateFormat = fmt
            if let d = df.date(from: texte) {
                return cal.date(bySettingHour: 14, minute: 0, second: 0, of: d) ?? d
            }
        }
        return nil
    }

    /// Libellé clair du compte à rebours ETA ("Aujourd'hui", "Demain", "Dans 3 jours").
    var compteAReboursETA: String? {
        if let target = dateLivraisonPourCalendrier {
            let cal = Calendar.current
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: target)).day ?? 0
            if days < 0 { return "Livraison imminente" }
            if days == 0 { return "Aujourd'hui" }
            if days == 1 { return "Demain" }
            return "Dans \(days) jours"
        }
        if let eta = etaTexte?.trimmingCharacters(in: .whitespacesAndNewlines), !eta.isEmpty {
            return eta
        }
        return nil
    }

    /// Durée écoulée depuis la première étape d'expédition.
    var dureeDepuisExpedition: String? {
        guard let premiere = etapes.min(by: { $0.date < $1.date })?.date else { return nil }
        let jours = max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: premiere), to: Calendar.current.startOfDay(for: Date())).day ?? 0)
        if jours == 0 { return "Expédié aujourd'hui" }
        if jours == 1 { return "En route depuis 1 jour" }
        return "En route depuis \(jours) jours"
    }

    var dateLivraisonReelle: Date? {
        guard statut == .delivered else { return nil }
        return dateLivraison ?? etapes.first(where: { $0.statut == .delivered })?.date ?? derniereMaj
    }

    /// Date limite légale de rétractation (14 jours après livraison pour un colis hors retour).
    var dateLimiteRetractation: Date? {
        guard !estRetour, let liv = dateLivraison ?? (statut == .delivered ? dateLivraisonReelle : nil) else {
            return nil
        }
        return Calendar.current.date(byAdding: .day, value: 14, to: liv)
    }

    var joursRestantsRetractation: Int? {
        guard let limite = dateLimiteRetractation else { return nil }
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: limite)).day
    }

    var estDansFenetreRetractation: Bool {
        guard !estRetour, statut == .delivered, let jours = joursRestantsRetractation else { return false }
        return jours >= 0 && jours <= 14
    }

    var aUnCodeRetrait: Bool {
        !(codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    static func exemplesDemo() -> [Colis] {
        let now = Date()
        func h(_ hoursAgo: Double) -> Date { now.addingTimeInterval(-hoursAgo * 3600) }
        return [
            Colis(
                numeroSuivi: "LP00648291045123",
                nom: "Clavier mécanique Low-Profile",
                marchand: "AliExpress",
                transporteurId: "cainiao",
                statut: .inTransit,
                progression: 0.68,
                etaTexte: "Aujourd'hui · 14h–18h",
                lieuActuel: "Roissy CDG, France",
                latitude: 49.0097,
                longitude: 2.5479,
                etapes: [
                    EtapeColis(date: h(52), titre: "Retenu en douane à l'import", detail: "Contrôle douanier en cours à Roissy CDG.", lieu: "Roissy CDG", statut: .inTransit, latitude: 49.0097, longitude: 2.5479),
                    EtapeColis(date: h(76), titre: "Arrivé en Europe", detail: "Enregistrement au hub européen de Liège.", lieu: "Liège", statut: .inTransit, latitude: 50.6326, longitude: 5.5797),
                    EtapeColis(date: h(112), titre: "Vol cargo parti", detail: "Vol international en direction de l'Europe.", lieu: "Hong Kong", statut: .inTransit, latitude: 22.3193, longitude: 114.1694),
                    EtapeColis(date: h(146), titre: "Expédié par le vendeur", detail: "Pris en charge par Cainiao au centre de tri.", lieu: "Shenzhen", statut: .shipped, latitude: 22.5431, longitude: 114.0579),
                    EtapeColis(date: h(162), titre: "Commande confirmée", detail: "Étiquette de transport générée.", lieu: "Shenzhen", statut: .ordered, latitude: 22.5431, longitude: 114.0579),
                ],
                urlSuivi: "https://global.cainiao.com/detail.htm?mailNoList=LP00648291045123",
                sourceEmail: true,
                estDemo: true,
                dateAjout: h(162),
                derniereMaj: h(52),
                noteServeur: "Colis de démonstration"
            ),
            Colis(
                numeroSuivi: "XT482910537FR",
                nom: "Coque MagSafe transparente",
                marchand: "Apple",
                transporteurId: "chronopost",
                statut: .outForDelivery,
                progression: 0.88,
                etaTexte: "Demain · avant 18h",
                lieuActuel: "Relais Pickup · 42 rue de Rennes, Paris",
                latitude: 48.853041,
                longitude: 2.332456,
                etapes: [
                    EtapeColis(date: h(1.5), titre: "Disponible en point relais", detail: "Votre colis vous attend au Relais Pickup 42 rue de Rennes.", lieu: "42 rue de Rennes, Paris", statut: .outForDelivery, latitude: 48.853041, longitude: 2.332456),
                    EtapeColis(date: h(8), titre: "Arrivé à l'agence de distribution", detail: "Tri final effectué à Gennevilliers.", lieu: "Gennevilliers", statut: .inTransit, latitude: 48.9333, longitude: 2.3000),
                    EtapeColis(date: h(22), titre: "En transit", detail: "Départ du hub national de Corbas.", lieu: "Lyon", statut: .inTransit, latitude: 45.7640, longitude: 4.8357),
                    EtapeColis(date: h(30), titre: "Pris en charge", detail: "Remis au transporteur par l'expéditeur.", lieu: "Lyon", statut: .shipped, latitude: 45.7640, longitude: 4.8357),
                ],
                urlSuivi: "https://www.chronopost.fr/tracking-no-cms/suivi-page?langue=fr&listeNumerosLT=XT482910537FR",
                sourceEmail: true,
                estDemo: true,
                dateAjout: h(30),
                derniereMaj: h(1.5),
                noteServeur: "Colis de démonstration",
                codeRetrait: "482910",
                noteRelais: "Relais Pickup, 42 rue de Rennes, 75006 Paris",
                pickupLat: 48.853041,
                pickupLon: 2.332456,
                dateLimiteRetrait: Calendar.current.date(byAdding: .day, value: 6, to: Date())
            ),
            Colis(
                numeroSuivi: "6A91827364551",
                nom: "Baskets retro running",
                marchand: "Vinted",
                transporteurId: "colissimo",
                statut: .shipped,
                progression: 0.34,
                etaTexte: "Dans 2–3 jours",
                lieuActuel: "Bordeaux, France",
                latitude: 44.8378,
                longitude: -0.5792,
                etapes: [
                    EtapeColis(date: h(98), titre: "Pris en charge par Colissimo", detail: "Dépôt en bureau de poste confirmé.", lieu: "Bordeaux", statut: .shipped, latitude: 44.8378, longitude: -0.5792),
                    EtapeColis(date: h(110), titre: "Étiquette créée", detail: "Colis en préparation par le vendeur.", lieu: "Bordeaux", statut: .ordered, latitude: 44.8378, longitude: -0.5792),
                ],
                urlSuivi: "https://www.laposte.fr/outils/suivre-vos-envois?code=6A91827364551",
                sourceEmail: false,
                estDemo: true,
                dateAjout: h(110),
                derniereMaj: h(98),
                noteServeur: "Colis de démonstration"
            ),
        ]
    }
}

/// Décision d'ouverture d'un colis demandé par une notification, un lien kargo://colis/<uuid> ou une capture CI.
enum OuvertureColisDemandee {
    enum Suite: Equatable {
        /// Le colis est dans le store : ouvrir sa fiche.
        case ouvrir
        /// Pas encore présent, synchro pas terminée : garder la demande.
        case conserver
        /// Toujours absent après la synchro : abandonner la demande.
        case abandonner
    }

    static func suite(present: Bool, synchroTerminee: Bool) -> Suite {
        if present { return .ouvrir }
        return synchroTerminee ? .abandonner : .conserver
    }
}
