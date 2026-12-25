import Foundation
import MapKit
import UIKit

/// Rend une capture Apple MapKit sombre, sobre et nette du trajet traversé par le colis
/// dans le conteneur App Group afin que la Live Activity (Écran verrouillé + Dynamic Island)
/// affiche une vraie carte tout en gardant `ContentState` < 1 Ko et la mémoire WidgetKit minimale.
enum LiveActivityMapRenderer {
    /// Taille logique calibrée pour iPhone 18 Pro Max (wide Lock Screen & Expanded Dynamic Island), @2x = 780x280 px.
    static let tailleCapture = CGSize(width: 390, height: 140)
    static let echelleCapture: CGFloat = 2.0

    /// Signature déterministe des coordonnées pour éviter de régénérer inutilement si la position n'a pas changé.
    static func signatureCoordonnees(pour colis: Colis) -> String {
        let pts = KargoHeroRouteGeometry.pointsParcours(pour: colis)
        var morceaux: [String] = []
        if let c = colis.coordonneeActuelle {
            morceaux.append(String(format: "c:%.4f,%.4f", c.latitude, c.longitude))
        }
        if let d = colis.suiviLivreur?.coordonnee {
            morceaux.append(String(format: "d:%.4f,%.4f", d.latitude, d.longitude))
        }
        for p in pts.suffix(12) {
            morceaux.append(String(format: "p:%.3f,%.3f", p.latitude, p.longitude))
        }
        morceaux.append("s:\(colis.statut.rawValue)")
        return morceaux.joined(separator: "|")
    }

    static func region(pour colis: Colis) -> MKCoordinateRegion? {
        let pts = KargoHeroRouteGeometry.pointsParcours(pour: colis)
        if pts.count >= 2 {
            let lats = pts.map(\.latitude)
            let lons = pts.map(\.longitude)
            if let minLat = lats.min(), let maxLat = lats.max(),
               let minLon = lons.min(), let maxLon = lons.max() {
                let rawLat = max(maxLat - minLat, 0.03)
                let rawLon = max(maxLon - minLon, 0.04)
                // Garde de l'espace en bas pour le fondu dégradé + bandeau texte de la Live Activity.
                let latDelta = min(rawLat * 2.15, 130)
                let lonDelta = min(rawLon * 1.75, 250)
                return MKCoordinateRegion(
                    center: CLLocationCoordinate2D(
                        latitude: (minLat + maxLat) * 0.5 - latDelta * 0.16,
                        longitude: (minLon + maxLon) * 0.5
                    ),
                    span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
                )
            }
        }
        if let drv = colis.suiviLivreur?.coordonnee {
            let span = 0.020
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: drv.latitude - span * 0.18, longitude: drv.longitude),
                span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span * 1.8)
            )
        }
        if let relais = colis.coordonneePointRelais {
            let span = 0.018
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: relais.latitude - span * 0.18, longitude: relais.longitude),
                span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span * 1.8)
            )
        }
        if let cur = colis.coordonneeActuelle {
            let span = 0.09
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: cur.latitude - span * 0.18, longitude: cur.longitude),
                span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span * 1.8)
            )
        }
        return nil
    }

    /// Génère et enregistre la carte JPEG dans l'App Group partagé (`live_activity_maps/<colisId>.jpg`).
    @MainActor
    static func genererCarte(pour colis: Colis) async -> String? {
        guard !KargoRuntime.estModeUITest else { return nil }
        guard let region = region(pour: colis) else { return nil }

        let options = MKMapSnapshotter.Options()
        options.region = region
        options.size = tailleCapture
        options.scale = echelleCapture
        options.showsBuildings = true
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        config.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = config

        let snapshotter = MKMapSnapshotter(options: options)
        do {
            let snapshot = try await snapshotter.start()
            let rendered = dessinerParcours(sur: snapshot, pour: colis)
            guard let jpeg = rendered.jpegData(compressionQuality: 0.76) else { return nil }
            return KargoLiveActivityMapStore.sauvegarder(data: jpeg, pour: colis.id.uuidString)
        } catch {
            return nil
        }
    }

    private static func dessinerParcours(sur snapshot: MKMapSnapshotter.Snapshot, pour colis: Colis) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = echelleCapture
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: tailleCapture, format: format)
        let accent: UIColor = (colis.statut == .exception) ? .systemRed : .systemBlue
        let points = KargoHeroRouteGeometry.pointsParcours(pour: colis)
        let courbe = KargoHeroRouteGeometry.interpolerCourbe(points: points, echantillonsParSegment: 18)

        return renderer.image { ctx in
            let cg = ctx.cgContext
            snapshot.image.draw(at: .zero)

            // Voile sombre ultra-subtil pour un contraste cinématique sur l'écran verrouillé
            cg.setFillColor(UIColor.black.withAlphaComponent(0.14).cgColor)
            cg.fill(CGRect(origin: .zero, size: tailleCapture))

            // 1. Tracé du chemin traversé avec halo fondu en bleu système Apple
            if courbe.count >= 2 {
                let path = UIBezierPath()
                for (i, coord) in courbe.enumerated() {
                    let p = snapshot.point(for: coord)
                    if i == 0 {
                        path.move(to: p)
                    } else {
                        path.addLine(to: p)
                    }
                }
                path.lineCapStyle = .round
                path.lineJoinStyle = .round

                // Halo doux
                cg.saveGState()
                accent.withAlphaComponent(0.28).setStroke()
                path.lineWidth = 9.0
                path.stroke()
                cg.restoreGState()

                // Tracé principal net
                cg.saveGState()
                accent.withAlphaComponent(0.95).setStroke()
                path.lineWidth = 3.2
                path.stroke()
                cg.restoreGState()

                // Étapes traversées (origine + checkpoints)
                for (idx, coord) in points.dropLast().enumerated() {
                    let p = snapshot.point(for: coord)
                    let r: CGFloat = (idx == 0) ? 4.2 : 3.2
                    let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                    cg.setFillColor(UIColor.white.withAlphaComponent(0.92).cgColor)
                    cg.fillEllipse(in: rect.insetBy(dx: -1.4, dy: -1.4))
                    cg.setFillColor(accent.cgColor)
                    cg.fillEllipse(in: rect)
                }
            }

            // 2. Marqueur principal de position actuelle du colis / point relais
            if let coord = colis.coordonneeActuelle {
                let p = snapshot.point(for: coord)
                let estRelais = colis.coordonneePointRelais != nil && (colis.statut == .outForDelivery || colis.aUnCodeRetrait)
                dessinerPin(
                    cg: cg,
                    centre: p,
                    couleur: accent,
                    symbole: estRelais ? "lock.open.fill" : colis.transporteur.symbole,
                    rayon: 12.5
                )
            }

            // 3. Marqueur livreur en direct si distinct
            if let drv = colis.suiviLivreur?.coordonnee {
                let p = snapshot.point(for: drv)
                dessinerPin(
                    cg: cg,
                    centre: p,
                    couleur: .systemGreen,
                    symbole: "box.truck.fill",
                    rayon: 11.0
                )
            }
        }
    }

    private static func dessinerPin(
        cg: CGContext,
        centre: CGPoint,
        couleur: UIColor,
        symbole: String,
        rayon: CGFloat
    ) {
        // Halo radial fondu
        let haloRadius = rayon * 2.35
        let colors = [
            couleur.withAlphaComponent(0.40).cgColor,
            couleur.withAlphaComponent(0.10).cgColor,
            UIColor.clear.cgColor,
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.55, 1.0]) {
            cg.drawRadialGradient(
                grad,
                startCenter: centre,
                startRadius: rayon * 0.4,
                endCenter: centre,
                endRadius: haloRadius,
                options: []
            )
        }

        // Disque + anneau blanc
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: 2), blur: 6, color: UIColor.black.withAlphaComponent(0.45).cgColor)
        let outer = CGRect(x: centre.x - rayon, y: centre.y - rayon, width: rayon * 2, height: rayon * 2)
        cg.setFillColor(UIColor.white.cgColor)
        cg.fillEllipse(in: outer)
        let inner = outer.insetBy(dx: 2.0, dy: 2.0)
        cg.setFillColor(couleur.cgColor)
        cg.fillEllipse(in: inner)
        cg.restoreGState()

        // Icône SF Symbol blanche au centre
        let symCfg = UIImage.SymbolConfiguration(pointSize: rayon * 0.85, weight: .bold)
        let icon = (UIImage(systemName: symbole, withConfiguration: symCfg)
            ?? UIImage(systemName: "shippingbox.fill", withConfiguration: symCfg))?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        if let icon {
            let sz = icon.size
            icon.draw(in: CGRect(x: centre.x - sz.width * 0.5, y: centre.y - sz.height * 0.5, width: sz.width, height: sz.height))
        }
    }
}
