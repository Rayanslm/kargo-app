import Foundation
import MapKit
import UIKit

/// Rend une capture Apple MapKit sombre, sobre et nette du trajet traversé par le colis
/// dans le conteneur App Group afin que la Live Activity (Écran verrouillé + Dynamic Island)
/// affiche une vraie carte tout en gardant `ContentState` < 1 Ko et la mémoire WidgetKit minimale.
enum LiveActivityMapRenderer {
    /// Tailles logiques calibrées séparément pour iPhone 18 Pro Max :
    /// - Lock Screen : 390×150 @2x (780×300 px), aligné sur la vue medium
    /// - Dynamic Island étendue : 390×90 @2x (780×180 px, zéro recadrage `.fill`)
    static let tailleLockScreen = CGSize(width: 390, height: 150)
    static let tailleDynamicIsland = CGSize(width: 390, height: 90)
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

    static func region(pour colis: Colis, variante: KargoLiveActivityMapStore.Variante = .lockScreen) -> MKCoordinateRegion? {
        let decalageBas: Double = (variante == .dynamicIsland) ? 0.08 : 0.16
        let ratioLon: Double = (variante == .dynamicIsland) ? 2.55 : 1.80
        var pts = KargoHeroRouteGeometry.pointsParcours(pour: colis)
        let indispensables: [CLLocationCoordinate2D?] = [
            colis.coordonneeActuelle,
            colis.suiviLivreur?.coordonnee,
            (colis.statut == .outForDelivery || colis.aUnCodeRetrait) ? colis.coordonneePointRelais : nil,
        ]
        for extra in indispensables.compactMap({ $0 }) {
            let dejaPresent = pts.contains {
                abs($0.latitude - extra.latitude) < 0.0001 && abs($0.longitude - extra.longitude) < 0.0001
            }
            if !dejaPresent {
                pts.append(extra)
            }
        }
        if pts.count >= 2 {
            let lats = pts.map(\.latitude)
            let lons = pts.map(\.longitude)
            if let minLat = lats.min(), let maxLat = lats.max(),
               let minLon = lons.min(), let maxLon = lons.max() {
                let rawLat = max(maxLat - minLat, 0.03)
                let rawLon = max(maxLon - minLon, 0.04)
                let latDelta = min(rawLat * (variante == .dynamicIsland ? 1.85 : 2.15), 130)
                let lonDelta = min(rawLon * (variante == .dynamicIsland ? 2.05 : 1.75), 250)
                return MKCoordinateRegion(
                    center: CLLocationCoordinate2D(
                        latitude: (minLat + maxLat) * 0.5 - latDelta * decalageBas,
                        longitude: (minLon + maxLon) * 0.5
                    ),
                    span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
                )
            }
        }
        if let drv = colis.suiviLivreur?.coordonnee {
            let span = 0.020
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: drv.latitude - span * decalageBas, longitude: drv.longitude),
                span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span * ratioLon)
            )
        }
        if let relais = colis.coordonneePointRelais {
            let span = 0.018
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: relais.latitude - span * decalageBas, longitude: relais.longitude),
                span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span * ratioLon)
            )
        }
        if let cur = colis.coordonneeActuelle {
            let span = 0.09
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: cur.latitude - span * decalageBas, longitude: cur.longitude),
                span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span * ratioLon)
            )
        }
        return nil
    }

    /// Génère en parallèle les deux captures (Lock Screen 390×140 et Dynamic Island 390×90) dans l'App Group partagé.
    @MainActor
    static func genererCartes(pour colis: Colis) async -> (lockScreen: String, dynamicIsland: String?)? {
        guard !KargoRuntime.estModeUITest else { return nil }
        async let lockFile = genererCapture(pour: colis, variante: .lockScreen, taille: tailleLockScreen)
        async let diFile = genererCapture(pour: colis, variante: .dynamicIsland, taille: tailleDynamicIsland)
        let (ls, di) = await (lockFile, diFile)
        guard let ls else { return nil }
        return (ls, di)
    }

    @MainActor
    private static func genererCapture(
        pour colis: Colis,
        variante: KargoLiveActivityMapStore.Variante,
        taille: CGSize
    ) async -> String? {
        if let region = region(pour: colis, variante: variante) {
            let options = MKMapSnapshotter.Options()
            options.region = region
            options.size = taille
            options.scale = echelleCapture
            options.showsBuildings = true
            options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
            let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
            config.pointOfInterestFilter = .excludingAll
            options.preferredConfiguration = config

            let snapshotter = MKMapSnapshotter(options: options)
            do {
                let snapshot = try await snapshotter.start()
                let rendered = dessinerParcours(sur: snapshot, pour: colis, taille: taille, compact: variante == .dynamicIsland)
                if let jpeg = rendered.jpegData(compressionQuality: 0.76),
                   let fichier = KargoLiveActivityMapStore.sauvegarder(data: jpeg, pour: colis.id.uuidString, variante: variante) {
                    return fichier
                }
            } catch {
                // Le rendu vectoriel de secours ci-dessous évite une carte grise/vide
                // lorsque MapKit ne parvient pas à télécharger ses tuiles.
            }
        }

        // Également utilisé lorsqu'aucune coordonnée n'est encore disponible :
        // la Live Activity ne reçoit jamais une image grise vide.
        let secours = dessinerCarteSecours(pour: colis, taille: taille, compact: variante == .dynamicIsland)
        guard let jpeg = secours.jpegData(compressionQuality: 0.82) else { return nil }
        return KargoLiveActivityMapStore.sauvegarder(data: jpeg, pour: colis.id.uuidString, variante: variante)
    }

    /// Carte vectorielle locale de secours : indépendante des tuiles réseau MapKit.
    /// Elle conserve le tracé réel des scans sans inventer de routes routières.
    private static func dessinerCarteSecours(pour colis: Colis, taille: CGSize, compact: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = echelleCapture
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: taille, format: format)
        let palette = couleurTraceSobre(pour: colis)
        var points = KargoHeroRouteGeometry.pointsParcours(pour: colis)
        let extras: [CLLocationCoordinate2D?] = [
            colis.coordonneeActuelle,
            colis.suiviLivreur?.coordonnee,
            (colis.statut == .outForDelivery || colis.aUnCodeRetrait || colis.estEnPointRelais)
                ? colis.coordonneePointRelais : nil
        ]
        for extra in extras.compactMap({ $0 }) {
            if !points.contains(where: {
                abs($0.latitude - extra.latitude) < 0.0001
                    && abs($0.longitude - extra.longitude) < 0.0001
            }) {
                points.append(extra)
            }
        }
        return renderer.image { context in
            let cg = context.cgContext
            let rect = CGRect(origin: .zero, size: taille)
            cg.setFillColor(UIColor(red: 0.075, green: 0.11, blue: 0.16, alpha: 1).cgColor)
            cg.fill(rect)

            // Quadrillage cartographique discret et rues schématiques.
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.075).cgColor)
            cg.setLineWidth(1)
            let step: CGFloat = compact ? 28 : 34
            var x: CGFloat = -taille.height
            while x < taille.width + taille.height {
                cg.move(to: CGPoint(x: x, y: 0))
                cg.addLine(to: CGPoint(x: x + taille.height, y: taille.height))
                x += step
            }
            cg.strokePath()
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.10).cgColor)
            cg.setLineWidth(compact ? 5 : 7)
            for fraction in [CGFloat(0.28), CGFloat(0.72)] {
                cg.move(to: CGPoint(x: 0, y: taille.height * fraction))
                cg.addLine(to: CGPoint(x: taille.width, y: taille.height * (fraction - 0.12)))
            }
            cg.strokePath()

            guard points.count >= 2 else {
                let center = CGPoint(x: taille.width * 0.5, y: taille.height * 0.5)
                cg.setFillColor(palette.trace.withAlphaComponent(0.22).cgColor)
                cg.fillEllipse(in: CGRect(x: center.x - 26, y: center.y - 26, width: 52, height: 52))
                cg.setFillColor(palette.pinFond.cgColor)
                cg.fillEllipse(in: CGRect(x: center.x - 12, y: center.y - 12, width: 24, height: 24))
                return
            }

            let lats = points.map(\.latitude)
            let lons = points.map(\.longitude)
            guard let minLat = lats.min(), let maxLat = lats.max(),
                  let minLon = lons.min(), let maxLon = lons.max() else { return }
            let pad: CGFloat = compact ? 18 : 24
            let usable = rect.insetBy(dx: pad, dy: pad)
            let latSpan = max(maxLat - minLat, 0.0001)
            let lonSpan = max(maxLon - minLon, 0.0001)
            func point(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
                let x = CGFloat((coordinate.longitude - minLon) / lonSpan)
                let y = CGFloat((coordinate.latitude - minLat) / latSpan)
                return CGPoint(x: usable.minX + x * usable.width,
                               y: usable.maxY - y * usable.height)
            }

            let path = UIBezierPath()
            for (index, coordinate) in points.enumerated() {
                let p = point(coordinate)
                if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            palette.trace.withAlphaComponent(0.24).setStroke()
            path.lineWidth = compact ? 7 : 9
            path.stroke()
            palette.trace.setStroke()
            path.lineWidth = compact ? 2.5 : 3
            path.stroke()

            let current = colis.suiviLivreur?.coordonnee ?? colis.coordonneeActuelle ?? points.last
            if let current {
                let p = point(current)
                let radius: CGFloat = compact ? 9 : 11
                cg.setFillColor(palette.trace.withAlphaComponent(0.28).cgColor)
                cg.fillEllipse(in: CGRect(x: p.x - radius * 2, y: p.y - radius * 2, width: radius * 4, height: radius * 4))
                cg.setFillColor(palette.pinFond.cgColor)
                cg.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
            }
        }
    }

    private static func couleurTraceSobre(pour colis: Colis) -> (trace: UIColor, pinFond: UIColor, pinIcone: UIColor) {
        switch colis.statut {
        case .exception:
            return (.systemRed, .systemRed, .white)
        case .outForDelivery, .delivered:
            return (.systemGreen, .systemGreen, .white)
        default:
            // Palette monochrome sobre : blanc pur/argenté sur fond de carte sombre (bleu Apple réservé à la Tab Bar)
            let encreClaire = UIColor(white: 0.95, alpha: 1.0)
            let pinSombre = UIColor(white: 0.14, alpha: 1.0)
            return (encreClaire, pinSombre, .white)
        }
    }

    private static func dessinerParcours(
        sur snapshot: MKMapSnapshotter.Snapshot,
        pour colis: Colis,
        taille: CGSize,
        compact: Bool
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = echelleCapture
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: taille, format: format)
        let palette = couleurTraceSobre(pour: colis)
        let points = KargoHeroRouteGeometry.pointsParcours(pour: colis)
        let courbe = KargoHeroRouteGeometry.interpolerCourbe(points: points, echantillonsParSegment: 18)

        return renderer.image { ctx in
            let cg = ctx.cgContext
            snapshot.image.draw(at: .zero)

            // Voile sombre ultra-subtil pour un contraste cinématique sur l'écran verrouillé
            cg.setFillColor(UIColor.black.withAlphaComponent(0.14).cgColor)
            cg.fill(CGRect(origin: .zero, size: taille))

            // 1. Tracé sobre du chemin traversé avec halo fondu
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
                palette.trace.withAlphaComponent(0.24).setStroke()
                path.lineWidth = compact ? 7.5 : 8.5
                path.stroke()
                cg.restoreGState()

                // Tracé principal net
                cg.saveGState()
                palette.trace.withAlphaComponent(0.92).setStroke()
                path.lineWidth = compact ? 2.6 : 3.0
                path.stroke()
                cg.restoreGState()

                // Étapes traversées (origine + checkpoints)
                for (idx, coord) in points.dropLast().enumerated() {
                    let p = snapshot.point(for: coord)
                    let r: CGFloat = (idx == 0) ? (compact ? 3.4 : 4.0) : (compact ? 2.6 : 3.0)
                    let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                    cg.setFillColor(UIColor.white.withAlphaComponent(0.92).cgColor)
                    cg.fillEllipse(in: rect.insetBy(dx: -1.3, dy: -1.3))
                    cg.setFillColor(palette.pinFond.cgColor)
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
                    couleurHalo: palette.trace,
                    couleurFond: palette.pinFond,
                    couleurIcone: palette.pinIcone,
                    symbole: estRelais ? "lock.open.fill" : colis.transporteur.symbole,
                    rayon: compact ? 10.5 : 12.0
                )
            }

            // 3. Marqueur livreur en direct si distinct (vert sémantique livraison live)
            if let drv = colis.suiviLivreur?.coordonnee {
                let p = snapshot.point(for: drv)
                dessinerPin(
                    cg: cg,
                    centre: p,
                    couleurHalo: .systemGreen,
                    couleurFond: .systemGreen,
                    couleurIcone: .white,
                    symbole: "box.truck.fill",
                    rayon: compact ? 9.5 : 11.0
                )
            }
        }
    }

    private static func dessinerPin(
        cg: CGContext,
        centre: CGPoint,
        couleurHalo: UIColor,
        couleurFond: UIColor,
        couleurIcone: UIColor,
        symbole: String,
        rayon: CGFloat
    ) {
        // Halo radial fondu
        let haloRadius = rayon * 2.35
        let colors = [
            couleurHalo.withAlphaComponent(0.36).cgColor,
            couleurHalo.withAlphaComponent(0.08).cgColor,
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
        cg.setFillColor(couleurFond.cgColor)
        cg.fillEllipse(in: inner)
        cg.restoreGState()

        // Icône SF Symbol centrée
        let symCfg = UIImage.SymbolConfiguration(pointSize: rayon * 0.85, weight: .bold)
        let icon = (UIImage(systemName: symbole, withConfiguration: symCfg)
            ?? UIImage(systemName: "shippingbox.fill", withConfiguration: symCfg))?
            .withTintColor(couleurIcone, renderingMode: .alwaysOriginal)
        if let icon {
            let sz = icon.size
            icon.draw(in: CGRect(x: centre.x - sz.width * 0.5, y: centre.y - sz.height * 0.5, width: sz.width, height: sz.height))
        }
    }
}
