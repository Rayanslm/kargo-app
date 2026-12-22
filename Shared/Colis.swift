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

    var transporteur: Transporteur {
        Transporteur.trouver(transporteurId)
    }

    var urlOfficielle: URL? {
        if let u = urlSuivi, let parsed = URL(string: u) {
            return parsed
        }
        return transporteur.url(pour: numeroSuivi)
    }

    var coordonneeActuelle: CLLocationCoordinate2D? {
        if let lat = latitude, let lon = longitude {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        return etapes.first(where: { $0.coordonnee != nil })?.coordonnee
    }

    /// Coordonnées ordonnées chronologiquement (départ → arrivée) pour tracer la polyline.
    var itineraire: [CLLocationCoordinate2D] {
        let ordonnes = etapes.sorted { $0.date < $1.date }.compactMap { $0.coordonnee }
        var uniques: [CLLocationCoordinate2D] = []
        for pt in ordonnes {
            if let last = uniques.last,
               abs(last.latitude - pt.latitude) < 0.01 && abs(last.longitude - pt.longitude) < 0.01 {
                continue
            }
            uniques.append(pt)
        }
        return uniques
    }

    var estActif: Bool {
        !archive && statut != .delivered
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
                etaTexte: "Demain · 14h–18h",
                lieuActuel: "Roissy CDG, France",
                latitude: 49.0097,
                longitude: 2.5479,
                etapes: [
                    EtapeColis(date: h(6), titre: "Dédouanement import terminé", detail: "Le colis a quitté la plateforme aéroportuaire de Roissy CDG.", lieu: "Roissy CDG", statut: .inTransit, latitude: 49.0097, longitude: 2.5479),
                    EtapeColis(date: h(28), titre: "Arrivé en Europe", detail: "Enregistrement au hub européen de Liège.", lieu: "Liège", statut: .inTransit, latitude: 50.6326, longitude: 5.5797),
                    EtapeColis(date: h(76), titre: "Vol cargo parti", detail: "Vol international en direction de l'Europe.", lieu: "Hong Kong", statut: .inTransit, latitude: 22.3193, longitude: 114.1694),
                    EtapeColis(date: h(110), titre: "Expédié par le vendeur", detail: "Pris en charge par Cainiao au centre de tri.", lieu: "Shenzhen", statut: .shipped, latitude: 22.5431, longitude: 114.0579),
                    EtapeColis(date: h(126), titre: "Commande confirmée", detail: "Étiquette de transport générée.", lieu: "Shenzhen", statut: .ordered, latitude: 22.5431, longitude: 114.0579),
                ],
                urlSuivi: "https://global.cainiao.com/detail.htm?mailNoList=LP00648291045123",
                sourceEmail: true,
                estDemo: true,
                derniereMaj: h(6),
                noteServeur: "Colis de démonstration"
            ),
            Colis(
                numeroSuivi: "XT482910537FR",
                nom: "Coque MagSafe transparente",
                marchand: "Apple",
                transporteurId: "chronopost",
                statut: .outForDelivery,
                progression: 0.88,
                etaTexte: "Aujourd'hui · avant 18h",
                lieuActuel: "Paris 15e, France",
                latitude: 48.8422,
                longitude: 2.2994,
                etapes: [
                    EtapeColis(date: h(1.5), titre: "En cours de livraison", detail: "Le chauffeur Chronopost est dans votre secteur.", lieu: "Paris", statut: .outForDelivery, latitude: 48.8566, longitude: 2.3522),
                    EtapeColis(date: h(8), titre: "Arrivé à l'agence de distribution", detail: "Tri final effectué à Gennevilliers.", lieu: "Gennevilliers", statut: .inTransit, latitude: 48.9333, longitude: 2.3000),
                    EtapeColis(date: h(22), titre: "En transit", detail: "Départ du hub national de Corbas.", lieu: "Lyon", statut: .inTransit, latitude: 45.7640, longitude: 4.8357),
                    EtapeColis(date: h(30), titre: "Pris en charge", detail: "Remis au transporteur par l'expéditeur.", lieu: "Lyon", statut: .shipped, latitude: 45.7640, longitude: 4.8357),
                ],
                urlSuivi: "https://www.chronopost.fr/tracking-no-cms/suivi-page?langue=fr&listeNumerosLT=XT482910537FR",
                sourceEmail: true,
                estDemo: true,
                derniereMaj: h(1.5),
                noteServeur: "Colis de démonstration"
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
                    EtapeColis(date: h(12), titre: "Pris en charge par Colissimo", detail: "Dépôt en bureau de poste confirmé.", lieu: "Bordeaux", statut: .shipped, latitude: 44.8378, longitude: -0.5792),
                    EtapeColis(date: h(20), titre: "Étiquette créée", detail: "Colis en préparation par le vendeur.", lieu: "Bordeaux", statut: .ordered, latitude: 44.8378, longitude: -0.5792),
                ],
                urlSuivi: "https://www.laposte.fr/outils/suivre-vos-envois?code=6A91827364551",
                sourceEmail: false,
                estDemo: true,
                derniereMaj: h(12),
                noteServeur: "Colis de démonstration"
            ),
        ]
    }
}
