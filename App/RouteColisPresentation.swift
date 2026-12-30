import CoreLocation
import Foundation
import SwiftUI

/// Moyen de transport déduit uniquement des événements réellement reçus du transporteur.
enum ModeTransportCarte: Equatable {
    case avion
    case bateau
    case voiture
    case velo
    case camion

    var symbole: String {
        switch self {
        case .avion: return "airplane"
        case .bateau: return "ferry.fill"
        case .voiture: return "car.fill"
        case .velo: return "bicycle"
        case .camion: return "box.truck.fill"
        }
    }

    var libelle: String {
        switch self {
        case .avion: return "Avion"
        case .bateau: return "Bateau"
        case .voiture: return "Voiture"
        case .velo: return "Vélo"
        case .camion: return "Camion"
        }
    }

    var amplitudeInclinaison: Double {
        switch self {
        case .avion: return 0.13
        case .bateau: return 0.095
        case .voiture: return 0.035
        case .velo: return 0.070
        case .camion: return 0.020
        }
    }

    var amplitudeHorizontale: CGFloat {
        switch self {
        case .avion: return 1.8
        case .bateau: return 0.8
        case .voiture: return 1.35
        case .velo: return 1.0
        case .camion: return 0.45
        }
    }

    var amplitudeVerticale: CGFloat {
        switch self {
        case .avion: return 1.8
        case .bateau: return 1.6
        case .voiture: return 0.35
        case .velo: return 0.9
        case .camion: return 0.25
        }
    }

    var dureeAnimation: Double {
        switch self {
        case .avion: return 1.20
        case .bateau: return 1.70
        case .voiture: return 0.48
        case .velo: return 0.58
        case .camion: return 0.68
        }
    }

    static func detecter(dans texte: String) -> ModeTransportCarte? {
        let t = texte.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        let contient: ([String]) -> Bool = { mots in mots.contains { t.contains($0) } }

        if contient(["avion", "par avion", "aeroport", "airport", "flight", "air freight", "air cargo", "fret aerien", "transport aerien", "cargo aerien", "airline"]) {
            return .avion
        }
        if contient(["bateau", "navire", "maritime", "ferry", "sea freight", "ship", "vessel", "port de ", "port d'"]) {
            return .bateau
        }
        if contient(["velo", "bicycle", "bike", "cycliste", "cargo bike", "coursier a velo"]) {
            return .velo
        }
        if contient(["voiture", "car ", "car-", "van ", "fourgon", "camion", "truck", "routier", "road freight", "transport routier"]) {
            return t.contains("camion") || t.contains("truck") || t.contains("poids lourd") ? .camion : .voiture
        }
        return nil
    }
}

extension Colis {
    var modeTransportCarte: ModeTransportCarte? {
        for etape in etapes.sorted(by: { $0.date > $1.date }) {
            let texte = [etape.titre, etape.detail, etape.lieu, etape.source ?? ""].joined(separator: " ")
            if let mode = ModeTransportCarte.detecter(dans: texte) { return mode }
        }
        let transporteurTexte = "\(transporteurId) \(transporteur.nom)"
        if let mode = ModeTransportCarte.detecter(dans: transporteurTexte) { return mode }
        if ["stuart", "urby"].contains(transporteurId.lowercased()) { return .velo }
        return nil
    }

    var symboleVehiculeCarte: String {
        modeTransportCarte?.symbole ?? transporteur.symbole
    }
}


/// Découpe la ligne des étapes connues sans inventer de géométrie routière.
/// Les coordonnées proviennent des événements transporteur et, si elle est récente,
/// de la position GPS réelle du livreur.
struct RouteColisPresentation {
    let parcouru: [CLLocationCoordinate2D]
    let restant: [CLLocationCoordinate2D]

    init(
        route: [CLLocationCoordinate2D],
        positionGPS: CLLocationCoordinate2D?,
        destinationRelais: CLLocationCoordinate2D?
    ) {
        guard route.count >= 2 else {
            parcouru = route
            restant = []
            return
        }

        if let positionGPS,
           let projection = Self.projection(positionGPS, sur: route),
           projection.distanceMetres <= 35_000 {
            var historique = Array(route.prefix(projection.segmentIndex + 1))
            if let last = historique.last, Self.distance(last, projection.coord) > 5 {
                historique.append(projection.coord)
            }
            var futur = [projection.coord]
            let suffixe = Array(route.dropFirst(projection.segmentIndex + 1))
            if let first = suffixe.first, Self.distance(first, projection.coord) <= 5 {
                futur.append(contentsOf: suffixe.dropFirst())
            } else {
                futur.append(contentsOf: suffixe)
            }
            parcouru = Self.sansDoublons(historique)
            restant = Self.sansDoublons(futur)
            return
        }

        // Sans GPS livreur récent, seule la destination relais peut être présentée comme
        // prochaine étape. Les autres points sont des événements déjà confirmés.
        if let destinationRelais, let last = route.last,
           Self.distance(destinationRelais, last) <= 25 {
            parcouru = Array(route.dropLast())
            restant = [route[route.count - 2], last]
        } else {
            parcouru = route
            restant = []
        }
    }

    private static func projection(
        _ point: CLLocationCoordinate2D,
        sur route: [CLLocationCoordinate2D]
    ) -> (segmentIndex: Int, coord: CLLocationCoordinate2D, distanceMetres: CLLocationDistance)? {
        guard route.count >= 2 else { return nil }
        let latitudeScale = cos(point.latitude * .pi / 180)
        var meilleure: (Int, CLLocationCoordinate2D, CLLocationDistance)?
        for index in 0..<(route.count - 1) {
            let a = route[index]
            let b = route[index + 1]
            let ax = (a.longitude - point.longitude) * latitudeScale
            let ay = a.latitude - point.latitude
            let bx = (b.longitude - point.longitude) * latitudeScale
            let by = b.latitude - point.latitude
            let dx = bx - ax
            let dy = by - ay
            let denominateur = dx * dx + dy * dy
            let t = denominateur > 0 ? min(max(-(ax * dx + ay * dy) / denominateur, 0), 1) : 0
            let coord = CLLocationCoordinate2D(
                latitude: a.latitude + (b.latitude - a.latitude) * t,
                longitude: a.longitude + (b.longitude - a.longitude) * t
            )
            let distance = Self.distance(point, coord)
            if meilleure == nil || distance < meilleure!.2 {
                meilleure = (index, coord, distance)
            }
        }
        guard let meilleure else { return nil }
        return (meilleure.0, meilleure.1, meilleure.2)
    }

    private static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    private static func sansDoublons(_ points: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
        var resultat: [CLLocationCoordinate2D] = []
        for point in points {
            if let last = resultat.last, distance(last, point) < 5 { continue }
            resultat.append(point)
        }
        return resultat
    }
}
