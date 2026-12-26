import CoreLocation
import Foundation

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
