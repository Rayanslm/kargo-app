import SwiftUI
import MapKit

struct KargoCarteIdentifiantsSelection: Equatable {
    let selectionId: UUID
    let selectionCarteId: UUID
}

enum KargoCarteRelaisPresentation {
    // Le modèle Colis n’expose pas d’identifiant d’établissement; la fusion reste bornée à 10⁻⁵° par axe.
    private static let toleranceDestinationDegres = 0.00001

    static func clustersParMembre(
        items: [Colis],
        positions: [UUID: CLLocationCoordinate2D],
        seuilMetres: CLLocationDistance
    ) -> [UUID: [Colis]] {
        guard seuilMetres.isFinite, seuilMetres >= 0 else { return [:] }
        let ordreCanonique = items.sorted { $0.id.uuidString < $1.id.uuidString }
        var visites = Set<UUID>()
        var groupes: [UUID: [Colis]] = [:]

        for colis in ordreCanonique where !visites.contains(colis.id) {
            guard let position = positions[colis.id] else { continue }
            let origine = CLLocation(latitude: position.latitude, longitude: position.longitude)
            let groupe = ordreCanonique.filter { autre in
                guard !visites.contains(autre.id), let coord = positions[autre.id] else { return false }
                return origine.distance(from: CLLocation(latitude: coord.latitude, longitude: coord.longitude)) <= seuilMetres
            }
            guard !groupe.isEmpty else { continue }
            visites.formUnion(groupe.map(\.id))
            for membre in groupe {
                groupes[membre.id] = groupe
            }
        }
        return groupes
    }

    static func representantVisibleDuCluster(
        membres: [Colis],
        positions: [UUID: CLLocationCoordinate2D]
    ) -> Colis? {
        membres.first { membre in
            guard let position = positions[membre.id] else { return false }
            return !masqueMarqueurColis(position, pour: membre)
        }
    }

    static func prochainColisDansCluster(_ membres: [Colis], selectionId: UUID?) -> Colis? {
        guard !membres.isEmpty else { return nil }
        let indexActuel = membres.firstIndex(where: { $0.id == selectionId }) ?? -1
        return membres[(indexActuel + 1) % membres.count]
    }

    static func labelAccessibiliteCluster(
        representant: Colis,
        membres: [Colis],
        selectionId: UUID?
    ) -> String {
        guard membres.count > 1 else { return "\(representant.nom), \(representant.lieuExactAffiche)" }
        if let selectionId, let choisi = membres.first(where: { $0.id == selectionId }) {
            return "Cluster de \(membres.count) colis. Colis sélectionné : \(choisi.nom), \(choisi.lieuExactAffiche). Touchez pour parcourir les colis."
        }
        return "Cluster de \(membres.count) colis. Position visible : \(representant.nom). Touchez pour parcourir les colis."
    }

    static func coordonneeAffichable(pour colis: Colis) -> CLLocationCoordinate2D? {
        guard colis.statutEffectif == .outForDelivery
                || colis.statutEffectif == .readyForPickup
                || colis.aUnCodeRetrait,
              let relais = colis.coordonneePointRelais,
              (-90.0...90.0).contains(relais.latitude),
              (-180.0...180.0).contains(relais.longitude),
              !(abs(relais.latitude) < 0.0001 && abs(relais.longitude) < 0.0001) else { return nil }
        return relais
    }

    static func masqueMarqueurColis(
        _ coordonnee: CLLocationCoordinate2D,
        pour colis: Colis,
        rayonMetres: CLLocationDistance = 30
    ) -> Bool {
        guard let relais = coordonneeAffichable(pour: colis), rayonMetres.isFinite, rayonMetres >= 0 else {
            return false
        }
        return distance(coordonnee, relais) <= rayonMetres
    }

    static func colisPourSelectionRelais(pour colis: Colis, parmi candidats: [Colis]) -> [Colis] {
        guard let relais = coordonneeAffichable(pour: colis) else { return [] }
        return candidats.filter { autre in
            guard let autreRelais = coordonneeAffichable(pour: autre) else { return false }
            return memeDestination(relais, autreRelais)
        }.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    static func estPremierRelaisPourDestination(pour colis: Colis, parmi candidats: [Colis]) -> Bool {
        guard let premier = colisPourSelectionRelais(pour: colis, parmi: candidats).first else { return false }
        return premier.id == colis.id
    }

    static func identifiantsSelectionApresChoixRelais(
        id: UUID,
        parmi candidats: [Colis]
    ) -> KargoCarteIdentifiantsSelection? {
        guard candidats.contains(where: { $0.id == id }) else { return nil }
        return identifiantsSelection(pour: id)
    }

    static func identifiantsSelection(pour id: UUID) -> KargoCarteIdentifiantsSelection {
        KargoCarteIdentifiantsSelection(selectionId: id, selectionCarteId: id)
    }

    static func labelAccessibiliteRelais(
        pour colis: Colis,
        parmi candidats: [Colis],
        selectionId: UUID?
    ) -> String {
        let associes = colisPourSelectionRelais(pour: colis, parmi: candidats)
        guard associes.count > 1 else {
            return "Point relais, \(colis.nom), \(colis.lieuExactAffiche)"
        }
        if let selectionId, let choisi = associes.first(where: { $0.id == selectionId }) {
            return "Point relais partagé. \(associes.count) colis. Colis sélectionné : \(choisi.nom), \(choisi.lieuExactAffiche). Touchez pour choisir un autre colis."
        }
        return "Point relais partagé. \(associes.count) colis. Touchez pour en choisir un."
    }

    private static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    private static func memeDestination(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Bool {
        abs(a.latitude - b.latitude) <= toleranceDestinationDegres
            && abs(a.longitude - b.longitude) <= toleranceDestinationDegres
    }
}

struct CarteColisView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private var estPaysageCompact: Bool { verticalSizeClass == .compact }
    private var estIPad: Bool { horizontalSizeClass == .regular && verticalSizeClass == .regular }
    private var estCaptureCarteCI: Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--screenshot-tab"), i + 1 < args.count else { return false }
        return args[i + 1] == "carte"
    }
    private var largeurMaxCarte: CGFloat { estPaysageCompact ? 300 : (estIPad ? 330 : 368) }

    @State private var position: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 46.8, longitude: 2.4),
            span: MKCoordinateSpan(latitudeDelta: 11, longitudeDelta: 11)
        )
    )
    @State private var spanCarte: CLLocationDegrees = 11
    @State private var selectionId: UUID?
    @State private var selectionCarteId: UUID?
    @State private var afficherSelectionRelais = false
    @State private var selectionRelaisIds: [UUID] = []
    @AppStorage("kargo_map_selected_parcel_id") private var mapSelectionKey = ""
    @State private var mapSelectionTask: Task<Void, Never>?
    @State private var ouvrirDetailId: UUID?
    @State private var afficherTournee = false
    @State private var coordonneeDepartInterpolation: CoordonneesColisAffichees?
    @State private var coordonneeCibleInterpolation: CoordonneesColisAffichees?
    @State private var progressionDepartInterpolation: Double = 0
    @State private var progressionCibleInterpolation: Double = 0
    @State private var debutInterpolationCoordonnee = Date()
    @State private var debutInterpolationProgression = Date()
    @State private var locationManager = KargoLocationManager.shared
    @Namespace private var carteScope
    @Namespace private var selectionCarteScope

    init(selectionInitiale: UUID? = nil) {
        _selectionId = State(initialValue: selectionInitiale)
        _selectionCarteId = State(initialValue: selectionInitiale)
    }

    private func coordonneeCarte(for colis: Colis) -> CLLocationCoordinate2D? {
        let gpsRecent: CLLocationCoordinate2D? = {
            guard let suivi = colis.suiviLivreur,
                  let coord = suivi.coordonnee,
                  let date = suivi.dernierePositionDate else { return nil }
            let age = Date().timeIntervalSince(date)
            return age >= 0 && age <= 20 * 60 ? coord : nil
        }()
        let dernierScan = colis.etapes.sorted { $0.date > $1.date }
            .first(where: { $0.coordonnee != nil })?.coordonnee
        if colis.estDisponibleRetrait, let relais = colis.coordonneePointRelais { return relais }
        return gpsRecent ?? colis.coordonneeActuelle ?? dernierScan ?? colis.coordonneePointRelais
    }

    /// Garde une portion continue de scans autour de la position affichée, sans relier des villes éloignées.
    private func routeLocale(pour colis: Colis, autour centre: CLLocationCoordinate2D?) -> [CLLocationCoordinate2D] {
        let route = colis.etapes
            .sorted { $0.date < $1.date }
            .compactMap(\.coordonnee)
            .filter {
                (-90.0...90.0).contains($0.latitude)
                    && (-180.0...180.0).contains($0.longitude)
                    && !(abs($0.latitude) < 0.0001 && abs($0.longitude) < 0.0001)
            }

        guard let centre else { return [] }
        guard let proche = route.indices.min(by: { index1, index2 in
            CLLocation(latitude: route[index1].latitude, longitude: route[index1].longitude)
                .distance(from: CLLocation(latitude: centre.latitude, longitude: centre.longitude))
                < CLLocation(latitude: route[index2].latitude, longitude: route[index2].longitude)
                    .distance(from: CLLocation(latitude: centre.latitude, longitude: centre.longitude))
        }) else { return [] }

        let rayon: CLLocationDistance = 90_000
        func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
            CLLocation(latitude: a.latitude, longitude: a.longitude)
                .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
        }
        guard distance(route[proche], centre) <= rayon else { return [] }
        var debut = proche
        while debut > 0, distance(route[debut - 1], centre) <= rayon,
              distance(route[debut - 1], route[debut]) <= rayon { debut -= 1 }
        var fin = proche
        while fin + 1 < route.count, distance(route[fin + 1], centre) <= rayon,
              distance(route[fin], route[fin + 1]) <= rayon { fin += 1 }
        return Array(route[debut...fin])
    }

    /// Flèche fixe au milieu du dernier segment connu; aucune flèche ne simule un trajet live.
    private func flecheDirection(_ route: [CLLocationCoordinate2D]) -> (coord: CLLocationCoordinate2D, angle: Double)? {
        guard route.count >= 2, let dernier = route.last else { return nil }
        let avant = route[route.count - 2]
        var deltaLongitude = dernier.longitude - avant.longitude
        if deltaLongitude > 180 { deltaLongitude -= 360 }
        if deltaLongitude < -180 { deltaLongitude += 360 }
        let deltaLatitude = dernier.latitude - avant.latitude
        let latMoyenne = (avant.latitude + dernier.latitude) * 0.5 * .pi / 180
        let deltaEst = deltaLongitude * cos(latMoyenne)
        guard abs(deltaEst) + abs(deltaLatitude) > 1e-8 else { return nil }
        var longitudeMilieu = avant.longitude + deltaLongitude * 0.5
        if longitudeMilieu > 180 { longitudeMilieu -= 360 }
        if longitudeMilieu < -180 { longitudeMilieu += 360 }
        return (
            CLLocationCoordinate2D(latitude: (avant.latitude + dernier.latitude) * 0.5, longitude: longitudeMilieu),
            atan2(deltaEst, deltaLatitude)
        )
    }

    private func vueFlecheDirection(angle: Double) -> some View {
        Image(systemName: "arrow.up")
            .font(.system(size: 10, weight: .black))
            .foregroundStyle(KargoPalette.encreInverse)
            .rotationEffect(.radians(angle))
            .padding(5)
            .background(KargoPalette.bleuApple, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.92), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.20), radius: 4, y: 2)
            .accessibilityLabel("Sens du trajet connu")
    }

    private var geolocalises: [Colis] {
        store.colisActifs.filter { coordonneeCarte(for: $0) != nil }
    }

    /// Prépare les groupes une seule fois par rendu de la vue, plutôt que dans chaque annotation MapKit.
    /// Le seuil ne change qu'à la fin d'un geste de caméra : aucun recalcul quadratique pendant le zoom.
    private func clustersParColis(pour items: [Colis]) -> [UUID: [Colis]] {
        let positions = Dictionary(uniqueKeysWithValues: items.compactMap { colis in
            coordonneeCarte(for: colis).map { (colis.id, $0) }
        })
        let seuil = min(max(spanCarte * 5_000, 85), 50_000)
        return KargoCarteRelaisPresentation.clustersParMembre(
            items: items,
            positions: positions,
            seuilMetres: seuil
        )
    }

    /// Signature de la seule position suivie : un autre colis ne doit pas déplacer la caméra.
    private var signaturePositionSelectionnee: String {
        guard let colis = colisSelectionne, let coord = coordonneeCarte(for: colis) else { return "aucune-position" }
        return "\(colis.id.uuidString):\(coord.latitude),\(coord.longitude)"
    }

    private var selectedColisID: UUID? { selectionCarteId ?? selectionId ?? geolocalises.first?.id }

    private var colisSelectionne: Colis? {
        guard let id = selectedColisID else { return geolocalises.first }
        return geolocalises.first { $0.id == id }
    }

    private var colisPourSelectionRelais: [Colis] {
        selectionRelaisIds.compactMap { id in geolocalises.first { $0.id == id } }
    }

    /// Cadre les scans et le relais comme repères distincts, autour de la position courante.
    private func regionSuivi(for colis: Colis, centre: CLLocationCoordinate2D) -> MKCoordinateRegion {
        let pointsRelais: [CLLocationCoordinate2D] = {
            guard let relais = KargoCarteRelaisPresentation.coordonneeAffichable(pour: colis),
                  CLLocation(latitude: centre.latitude, longitude: centre.longitude)
                    .distance(from: CLLocation(latitude: relais.latitude, longitude: relais.longitude)) <= 90_000 else {
                return []
            }
            return [relais]
        }()
        let points = routeLocale(pour: colis, autour: centre) + [centre] + pointsRelais
        let latitudes = points.map(\.latitude)
        let longitudes = points.map(\.longitude)
        let base = min(max(spanCarte.isFinite ? spanCarte : 0.12, 0.12), 0.55)
        let latDelta: Double
        let lonDelta: Double
        if let minLat = latitudes.min(), let maxLat = latitudes.max(),
           let minLon = longitudes.min(), let maxLon = longitudes.max() {
            latDelta = min(max(max(base, max(abs(maxLat - centre.latitude), abs(centre.latitude - minLat)) * 2.35), 0.12), 140)
            lonDelta = min(max(max(base, max(abs(maxLon - centre.longitude), abs(centre.longitude - minLon)) * 2.35), 0.12), 300)
        } else {
            latDelta = base
            lonDelta = base
        }
        return MKCoordinateRegion(
            center: centre,
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }

    private func fractionInterpolation(aLaDate date: Date, depuis debut: Date) -> Double {
        min(max(date.timeIntervalSince(debut) / (reduceMotion ? 0.01 : 1.8), 0), 1)
    }

    private func coordonneeAffichee(for colis: Colis, aLaDate date: Date) -> CLLocationCoordinate2D? {
        guard colis.id == selectedColisID,
              let depart = coordonneeDepartInterpolation,
              let cible = coordonneeCibleInterpolation else { return coordonneeCarte(for: colis) }
        if reduceMotion { return cible.coordonnee }
        return depart.interpoler(
            vers: cible,
            fraction: fractionInterpolation(aLaDate: date, depuis: debutInterpolationCoordonnee)
        ).coordonnee
    }

    private func progressionAffichee(for colis: Colis, aLaDate date: Date) -> Double {
        let brute = colis.progressionNormalisee
        guard colis.id == selectedColisID else { return brute }
        if reduceMotion { return progressionCibleInterpolation }
        let t = fractionInterpolation(aLaDate: date, depuis: debutInterpolationProgression)
        return progressionDepartInterpolation + (progressionCibleInterpolation - progressionDepartInterpolation) * t
    }

    @MapContentBuilder
    private func contenuRoutesCarte(
        parcouru: [CLLocationCoordinate2D],
        restant: [CLLocationCoordinate2D],
        selectionnee: Bool
    ) -> some MapContent {
        if parcouru.count >= 2 {
            MapPolyline(coordinates: parcouru)
                .stroke(
                    KargoPalette.accent.opacity(selectionnee ? 0.92 : 0.28),
                    style: StrokeStyle(lineWidth: selectionnee ? 4.5 : 2.5, lineCap: .round, lineJoin: .round)
                )
        }
        if restant.count >= 2 {
            MapPolyline(coordinates: restant)
                .stroke(
                    Color.secondary.opacity(selectionnee ? 0.58 : 0.22),
                    style: StrokeStyle(lineWidth: selectionnee ? 2.6 : 1.8, lineCap: .round, lineJoin: .round, dash: [3, 6])
                )
        }
    }

    private func coordonneeLivreurFiable(pour colis: Colis) -> CLLocationCoordinate2D? {
        guard colis.afficheSuiviLivreur, let suivi = colis.suiviLivreur,
              let coord = suivi.coordonnee,
              let date = suivi.dernierePositionDate,
              Date().timeIntervalSince(date) >= 0,
              Date().timeIntervalSince(date) <= 20 * 60 else { return nil }
        return coord
    }

    @MapContentBuilder
    private func contenuItineraireCarte(
        pour colis: Colis,
        route: [CLLocationCoordinate2D],
        coordonneeAffichee: CLLocationCoordinate2D?,
        selectionnee: Bool,
        gpsLivreurFiable: CLLocationCoordinate2D?
    ) -> some MapContent {
        let positionGPSAnimee: CLLocationCoordinate2D? = {
            guard colis.id == selectedColisID, gpsLivreurFiable != nil else { return gpsLivreurFiable }
            return coordonneeAffichee
        }()
        let segments = RouteColisPresentation(
            route: route,
            positionGPS: positionGPSAnimee
        )
        contenuRoutesCarte(
            parcouru: segments.parcouru,
            restant: segments.restant,
            selectionnee: selectionnee
        )

        let routeDirectionnelle = segments.restant.count >= 2 ? segments.restant : segments.parcouru
        if selectionnee, let direction = flecheDirection(routeDirectionnelle) {
            Annotation("Sens du trajet", coordinate: direction.coord, anchor: .center) {
                vueFlecheDirection(angle: direction.angle)
            }
        }
    }

    @MapContentBuilder
    private func contenuClusterCarte(
        pour colis: Colis,
        clusters: [UUID: [Colis]],
        aLaDate date: Date
    ) -> some MapContent {
        let cluster = clusters[colis.id] ?? [colis]
        let positionsCluster = Dictionary(uniqueKeysWithValues: cluster.compactMap { membre in
            coordonneeAffichee(for: membre, aLaDate: date).map { (membre.id, $0) }
        })
        if let representant = KargoCarteRelaisPresentation.representantVisibleDuCluster(
            membres: cluster,
            positions: positionsCluster
        ), representant.id == colis.id,
           let coord = coordonneeAffichee(for: representant, aLaDate: date) {
            let labelCluster = KargoCarteRelaisPresentation.labelAccessibiliteCluster(
                representant: representant,
                membres: cluster,
                selectionId: selectedColisID
            )
            let clusterSelectionne = cluster.contains { $0.id == selectedColisID }
            let selectionCarteDansCluster = cluster.contains { $0.id == selectionCarteId }
            Annotation(cluster.count == 1 ? "1 colis" : "\(cluster.count) colis", coordinate: coord, anchor: .center) {
                Button {
                    KargoHaptics.selection()
                    guard let prochain = KargoCarteRelaisPresentation.prochainColisDansCluster(
                        cluster,
                        selectionId: selectionId
                    ) else { return }
                    let selection = KargoCarteRelaisPresentation.identifiantsSelection(pour: prochain.id)
                    selectionId = selection.selectionId
                    selectionCarteId = selection.selectionCarteId
                } label: {
                    KargoParcelMapMarker(
                        symbol: representant.symboleVehiculeCarte,
                        accent: representant.statutEffectif == .exception ? KargoPalette.carmin : representant.statutEffectif.couleur,
                        selected: clusterSelectionne,
                        size: 34,
                        mode: representant.modeTransportCarte,
                        animable: false
                    )
                    .scaleEffect(selectionCarteDansCluster ? 1.08 : 1.0)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.circle)
                    .animation(KargoAnim.interaction(reduceMotion), value: selectionCarteId)
                    .accessibilityLabel(Text(labelCluster))
                }
                .buttonStyle(.plain)
            }
        }
    }

    @MapContentBuilder
    private func contenuRelaisCarte(pour colis: Colis, parmi items: [Colis]) -> some MapContent {
        if let relais = KargoCarteRelaisPresentation.coordonneeAffichable(pour: colis),
           KargoCarteRelaisPresentation.estPremierRelaisPourDestination(pour: colis, parmi: items) {
            let colisAssocies = KargoCarteRelaisPresentation.colisPourSelectionRelais(
                pour: colis,
                parmi: items
            )
            let labelRelais = KargoCarteRelaisPresentation.labelAccessibiliteRelais(
                pour: colis,
                parmi: items,
                selectionId: selectedColisID
            )
            let relaisSelectionne = selectedColisID.map { id in
                colisAssocies.contains { $0.id == id }
            } ?? false
            Annotation(labelRelais, coordinate: relais, anchor: .bottom) {
                Button {
                    KargoHaptics.selection()
                    if colisAssocies.count > 1 {
                        selectionRelaisIds = colisAssocies.map(\.id)
                        afficherSelectionRelais = true
                    } else {
                        selectionId = colis.id
                        selectionCarteId = colis.id
                    }
                } label: {
                    KargoParcelMapMarker(
                        symbol: "mappin.and.ellipse",
                        accent: KargoPalette.accent,
                        selected: relaisSelectionne,
                        size: 34,
                        mode: nil,
                        animable: false
                    )
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.circle)
                    .accessibilityLabel(Text(labelRelais))
                }
                .buttonStyle(.plain)
            }
        }
    }

    @MapContentBuilder
    private func contenuLivreurCarte(
        pour colis: Colis,
        coordonnee: CLLocationCoordinate2D?
    ) -> some MapContent {
        if let drvCoord = coordonnee {
            Annotation("Livreur · \(colis.nom)", coordinate: drvCoord, anchor: .center) {
                Button {
                    KargoHaptics.selection()
                    selectionId = colis.id
                    withAnimation(KargoAnim.camera(reduceMotion)) {
                        position = .region(MKCoordinateRegion(
                            center: drvCoord,
                            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
                        ))
                    }
                } label: {
                    KargoParcelMapMarker(
                        symbol: "box.truck.fill",
                        accent: KargoPalette.accent,
                        selected: selectedColisID == colis.id,
                        size: 34,
                        mode: .camion,
                        animable: false
                    )
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
            }
        }
    }

    var body: some View {
        let items = geolocalises
        let clusters = clustersParColis(pour: items)
        NavigationStack {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: scenePhase != .active || reduceMotion || estCaptureCarteCI)) { horloge in
            Map(position: $position, scope: carteScope) {
                ForEach(items) { c in
                    let route = routeLocale(pour: c, autour: coordonneeCarte(for: c))
                    let isSelected: Bool = selectionCarteId.map { $0 == c.id } ?? true
                    let coordonneeAffichee = coordonneeAffichee(for: c, aLaDate: horloge.date)
                    let gpsLivreurFiable = coordonneeLivreurFiable(pour: c)
                    contenuItineraireCarte(
                        pour: c,
                        route: route,
                        coordonneeAffichee: coordonneeAffichee,
                        selectionnee: isSelected,
                        gpsLivreurFiable: gpsLivreurFiable
                    )
                    contenuClusterCarte(pour: c, clusters: clusters, aLaDate: horloge.date)
                    contenuRelaisCarte(pour: c, parmi: items)
                    contenuLivreurCarte(pour: c, coordonnee: gpsLivreurFiable)
                }
            }
            .onMapCameraChange(frequency: .onEnd) { contexte in
                spanCarte = contexte.region.span.longitudeDelta
            }
            .mapCameraKeyframeAnimator(trigger: selectedColisID?.uuidString ?? "aucun-colis") { camera in
                let colis = colisSelectionne
                let cible = colis.flatMap { coordonneeCarte(for: $0) } ?? camera.centerCoordinate
                let region = colis.map { regionSuivi(for: $0, centre: cible) }
                    ?? MKCoordinateRegion(
                        center: cible,
                        span: MKCoordinateSpan(latitudeDelta: spanCarte, longitudeDelta: spanCarte)
                    )
                let distanceCible = min(
                    max(max(region.span.latitudeDelta, region.span.longitudeDelta) * 111_000 * 0.9, 1_200),
                    15_000_000
                )
                let duree = reduceMotion ? 0.01 : 1.8
                KeyframeTrack(\MapCamera.centerCoordinate) {
                    CubicKeyframe(region.center, duration: duree)
                }
                KeyframeTrack(\MapCamera.distance) {
                    CubicKeyframe(distanceCible, duration: duree)
                }
                KeyframeTrack(\MapCamera.heading) {
                    LinearKeyframe(camera.heading, duration: duree)
                }
                KeyframeTrack(\MapCamera.pitch) {
                    LinearKeyframe(camera.pitch, duration: duree)
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted))
            .mapControls { MapCompass().mapControlVisibility(.hidden) }
            // Seul le fond cartographique passe sous la barre d'état ; le panneau garde
            // la zone sûre inférieure pour ne jamais traverser le Liquid Glass de l'onglet.
            // Le bord bas reste dans la zone sûre pour que l'attribution Plans ne passe pas sous l'onglet.
            .ignoresSafeArea(edges: .top)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                panneauBas(date: horloge.date)
                    // La barre d’onglets iOS 27 flotte au-dessus du bord de safe area.
                    // Cette réserve maintient la fiche du colis entièrement au-dessus au repos.
                    .padding(.bottom, estPaysageCompact ? 38 : (estIPad ? 58 : 50))
            }
            .overlay(alignment: .topLeading) {
                hudSuperieurGauche
                    .padding(.top, 8)
                    .padding(.leading, 16)
                    .safeAreaPadding(.top)
            }
            .overlay(alignment: .topTrailing) {
                VStack(alignment: .trailing, spacing: 10) {
                    if !geolocalises.isEmpty {
                        GlassEffectContainer(spacing: 8) {
                            VStack(spacing: 0) {
                                boutonCluster("list.bullet.rectangle.portrait", label: "Mode Tournée") { afficherTournee = true }
                                separateurCommandesCarte
                                if let sel = colisSelectionne, selectionId != nil {
                                    boutonCluster("scope", label: "Centrer précisément") { centrerPrecisement(sel) }
                                    separateurCommandesCarte
                                }
                                boutonCluster("location", label: "Ma position") {
                                    locationManager.rafraichirSiAutorise()
                                    withAnimation(.snappy) { position = .userLocation(fallback: position) }
                                }
                                separateurCommandesCarte
                                boutonCluster("arrow.up.left.and.arrow.down.right", label: "Tout afficher") {
                                    selectionId = nil
                                    ajusterTout()
                                }
                            }
                            .padding(5)
                            .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.24), lineWidth: 1)
                            }
                            .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
                        }
                    }
                    MapCompass(scope: carteScope)
                    MapScaleView(scope: carteScope)
                }
                .padding(.top, 8)
                .padding(.trailing, 16)
                .safeAreaPadding(.top)
            }
            .mapScope(carteScope)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $ouvrirDetailId) { id in
                ColisDetailView(colisId: id)
            }
            .sheet(isPresented: $afficherTournee) {
                TourneeRelaisView()
            }
            .confirmationDialog(
                "Choisir un colis",
                isPresented: $afficherSelectionRelais,
                titleVisibility: .visible
            ) {
                ForEach(colisPourSelectionRelais) { colis in
                    Button("\(colis.nom) · \(colis.lieuExactAffiche)") {
                        guard let selection = KargoCarteRelaisPresentation.identifiantsSelectionApresChoixRelais(
                            id: colis.id,
                            parmi: colisPourSelectionRelais
                        ) else { return }
                        selectionId = selection.selectionId
                        selectionCarteId = selection.selectionCarteId
                        selectionRelaisIds = []
                    }
                    .accessibilityLabel(Text("Choisir \(colis.nom), \(colis.lieuExactAffiche)"))
                }
                Button("Annuler", role: .cancel) {
                    selectionRelaisIds = []
                }
            } message: {
                Text("\(colisPourSelectionRelais.count) colis partagent ce point relais.")
            }
            .onDisappear {
                mapSelectionTask?.cancel()
            }
            .onChange(of: mapSelectionKey) { _, raw in
                guard let id = UUID(uuidString: raw), geolocalises.contains(where: { $0.id == id }) else { return }
                selectionId = id
                selectionCarteId = id
            }
            .onAppear {
                locationManager.rafraichirSiAutorise()
                if let id = UUID(uuidString: mapSelectionKey) ?? selectionId,
                   let colis = geolocalises.first(where: { $0.id == id }) {
                    selectionId = id
                    selectionCarteId = id
                    centrerTrajet(colis)
                } else if estCaptureCarteCI, let premier = geolocalises.first {
                    selectionId = premier.id
                    selectionCarteId = premier.id
                    centrerTrajet(premier)
                } else if !geolocalises.isEmpty {
                    ajusterTout()
                }
            }
            }
            .task(id: selectedColisID) {
                guard let id = selectedColisID,
                      let colis = geolocalises.first(where: { $0.id == id }) else { return }
                let coordonnee = coordonneeCarte(for: colis).map(CoordonneesColisAffichees.init)
                coordonneeDepartInterpolation = coordonnee
                coordonneeCibleInterpolation = coordonnee
                let progression = colis.progressionNormalisee
                progressionDepartInterpolation = progression
                progressionCibleInterpolation = progression
                let maintenant = Date()
                debutInterpolationCoordonnee = maintenant
                debutInterpolationProgression = maintenant
            }
            .onChange(of: signaturePositionSelectionnee) { _, _ in
                guard let colis = colisSelectionne, let cible = coordonneeCarte(for: colis) else { return }
                let maintenant = Date()
                let depart = coordonneeAffichee(for: colis, aLaDate: maintenant)
                    .map(CoordonneesColisAffichees.init) ?? CoordonneesColisAffichees(cible)
                coordonneeDepartInterpolation = depart
                coordonneeCibleInterpolation = CoordonneesColisAffichees(cible)
                debutInterpolationCoordonnee = maintenant
            }
            .onChange(of: colisSelectionne?.progression) { _, nouvelleProgression in
                guard let colis = colisSelectionne, let nouvelleProgression else { return }
                let maintenant = Date()
                progressionDepartInterpolation = progressionAffichee(for: colis, aLaDate: maintenant)
                progressionCibleInterpolation = nouvelleProgression.isFinite ? min(max(nouvelleProgression, 0), 1) : 0
                debutInterpolationProgression = maintenant
            }
        }
    }

    // MARK: - HUD supérieur gauche Liquid Glass

    private var hudSuperieurGauche: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Carte")
                .font(.headline.weight(.bold))
                .foregroundStyle(.primary)
            HStack(spacing: 7) {
                Image(systemName: "shippingbox.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(geolocalises.count == 1 ? "1 colis localisé" : "\(geolocalises.count) colis localisés")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .kargoGlassCard(cornerRadius: 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(geolocalises.count == 1 ? "Carte. 1 colis localisé" : "Carte. \(geolocalises.count) colis localisés")
    }

    // MARK: - Panneau bas & Carrousel flottant

    @ViewBuilder
    private func panneauBas(date: Date) -> some View {
        VStack(spacing: 12) {
            if geolocalises.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "map")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("Aucun colis géolocalisé")
                        .font(.headline)
                    Text("Les étapes contenant une ville ou une adresse de point relais s'affichent ici avec précision.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .kargoGlassCard(cornerRadius: KargoRayon.primaire)
                .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: 12) {
                        ForEach(geolocalises) { c in
                            carteCarrousel(c, date: date)
                                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                    content
                                        .scaleEffect(phase.isIdentity ? 1 : 0.975)
                                        .opacity(phase.isIdentity ? 1 : 0.88)
                                }
                                .containerRelativeFrame(.horizontal) { length, _ in
                                    min(max(length - 32, 260), largeurMaxCarte)
                                }
                                .id(c.id)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .scrollTargetLayout()
                }
                .fixedSize(horizontal: false, vertical: true)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $selectionId, anchor: .center)
                .onChange(of: selectionId) { _, newId in
                    mapSelectionTask?.cancel()
                    guard let newId else {
                        selectionCarteId = nil
                        return
                    }
                    KargoHaptics.selection()
                    mapSelectionTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 180_000_000)
                        guard !Task.isCancelled,
                              geolocalises.contains(where: { $0.id == newId }) else { return }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) {
                            selectionCarteId = newId
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("map-bottom-panel")
    }

    private func centrerPrecisement(_ c: Colis) {
        let dateGPS = c.suiviLivreur?.dernierePositionDate
        let gpsRecent = (dateGPS.map {
            Date().timeIntervalSince($0) >= 0 && Date().timeIntervalSince($0) <= 20 * 60
        } ?? false) ? c.suiviLivreur?.coordonnee : nil
        guard let coord = gpsRecent ?? coordonneeCarte(for: c) else { return }
        KargoHaptics.impact(.light)
        let spanValue: Double = (c.coordonneePointRelais != nil || c.statutEffectif == .outForDelivery) ? 0.008 : 0.08
        withAnimation(KargoAnim.camera(reduceMotion)) {
            position = .region(MKCoordinateRegion(
                center: coord,
                span: MKCoordinateSpan(latitudeDelta: spanValue, longitudeDelta: spanValue)
            ))
        }
    }

    private func centrerTrajet(_ c: Colis) {
        let dateGPS = c.suiviLivreur?.dernierePositionDate
        let gpsRecent = (dateGPS.map {
            Date().timeIntervalSince($0) >= 0 && Date().timeIntervalSince($0) <= 20 * 60
        } ?? false) ? c.suiviLivreur?.coordonnee : nil
        let dernierPointConfirme = c.etapes.sorted { $0.date > $1.date }
            .first(where: { $0.coordonnee != nil })?.coordonnee
        guard let centre = gpsRecent ?? c.coordonneeActuelle ?? dernierPointConfirme ?? c.coordonneePointRelais else { return }

        // Le carrousel ne modifie que le centre : le niveau de zoom/padding reste constant
        // entre 1/3, 2/3 et 3/3. Le geste de zoom de l'utilisateur reste respecté.
        var centreCarte = centre
        if let relais = c.coordonneePointRelais {
            let distance = CLLocation(latitude: centre.latitude, longitude: centre.longitude)
                .distance(from: CLLocation(latitude: relais.latitude, longitude: relais.longitude))
            if distance <= 35_000 {
                centreCarte = CLLocationCoordinate2D(
                    latitude: (centre.latitude + relais.latitude) / 2,
                    longitude: (centre.longitude + relais.longitude) / 2
                )
            }
        }
        let delta = min(max(spanCarte.isFinite ? spanCarte : 0.55, 0.12), 0.55)
        let region = MKCoordinateRegion(
            center: centreCarte,
            span: MKCoordinateSpan(latitudeDelta: delta, longitudeDelta: delta)
        )
        withAnimation(KargoAnim.camera(reduceMotion)) {
            position = .region(region)
        }
    }

    private func boutonCluster(_ symbole: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            KargoHaptics.selection()
            action()
        } label: {
            Image(systemName: symbole)
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary)
                .frame(width: 46, height: 46)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .kargoGlassCapsule(interactive: true)
        .accessibilityLabel(label)
    }

    private var separateurCommandesCarte: some View {
        Rectangle()
            .fill(KargoPalette.bordureSubtile)
            .frame(width: 26, height: 0.7)
            .padding(.vertical, 2)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func carteCarrousel(_ c: Colis, date: Date) -> some View {
        let estActif = selectionId == c.id
        let estRelaisPrecis = c.coordonneePointRelais != nil
        let couleurTransporteur = KargoPalette.couleurTransporteur(c.transporteurId, fallback: c.statutEffectif.couleur)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                KargoCarrierMonogram(
                    transporteur: c.transporteur,
                    couleurAccent: couleurTransporteur,
                    taille: 38,
                    estLive: c.statutEffectif == .outForDelivery
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(c.nom)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                        .truncationMode(.tail)
                    Text("\(c.transporteur.nom) · \(c.dateDernierePosition.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).hour().minute()))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.72)
                }
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)

                Spacer(minLength: 4)

                if c.photoTransporteur?.aContenu == true {
                    Image(systemName: "camera.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(6)
                        .background(KargoPalette.surfaceSubtile, in: .circle)
                }
                if estRelaisPrecis {
                    Image(systemName: "mappin.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !estPaysageCompact {
                KargoMiniRail(progression: progressionAffichee(for: c, aLaDate: date), couleur: c.statutEffectif.couleur)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: c.estEnPointRelais ? "mappin.and.ellipse" : "location.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                        Text(c.lieuExactAffiche)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 8) {
                        if estActif, let coord = c.coordonneeActuelle,
                           let dist = locationManager.distanceFormatee(vers: coord) {
                            Label(dist, systemImage: "location.fill")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(KargoPalette.accent)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        Spacer(minLength: 4)
                        if let eta = c.compteAReboursETA {
                            Text(eta)
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(c.statutEffectif.couleur)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }

            if !estPaysageCompact && !estIPad {
                HStack(spacing: 8) {
                    Button {
                        centrerPrecisement(c)
                    } label: {
                        Label("Zoom", systemImage: "scope")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .kargoGlassCapsule(interactive: true)
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)

                    Menu {
                        Button {
                            ouvrirDansPlans(c, mode: .pied)
                        } label: {
                            Label("À pied", systemImage: "figure.walk")
                        }
                        Button {
                            ouvrirDansPlans(c, mode: .voiture)
                        } label: {
                            Label("En voiture", systemImage: "car.fill")
                        }
                    } label: {
                        Label("Plans", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .kargoGlassCapsule(interactive: true)
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)

                    Button {
                        ouvrirDetailId = c.id
                    } label: {
                        Label("Fiche", systemImage: "arrow.right.circle.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10)
                    }
                    .buttonStyle(.plain)
                    .kargoGlassCapsule(interactive: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(estPaysageCompact ? 11 : 15)
        // Une surface non interactive évite le contour système qui déborde au toucher prolongé.
        // Le clipping suit exactement le même rayon que le verre et le carrousel garde 16 pt de marge.
        .kargoGlassCard(cornerRadius: KargoRayon.secondaire, interactive: false)
        .overlay {
            if estActif {
                RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous)
                    .fill(Color.primary.opacity(0.025))
                    .matchedGeometryEffect(id: "kargo-selected-map-card", in: selectionCarteScope)
                    .allowsHitTesting(false)
            }
        }
        .shadow(color: .black.opacity(estActif ? 0.085 : 0.045), radius: estActif ? 11 : 7, y: estActif ? 4 : 2)
        .contentShape(RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous))
        .animation(KargoAnim.swipe(reduceMotion), value: estActif)
        .onAppear {
            guard selectionId == nil, let premier = geolocalises.first else { return }
            selectionId = premier.id
            selectionCarteId = premier.id
        }
        .onTapGesture {
            KargoHaptics.selection()
            if estActif {
                ouvrirDetailId = c.id
            } else {
                withAnimation(KargoAnim.swipe(reduceMotion)) {
                    selectionId = c.id
                }
            }
        }
    }

    private func ouvrirDansPlans(_ c: Colis, mode: ModeTrajet = .pied) {
        guard let coord = c.coordonneeActuelle else { return }
        KargoLocationManager.ouvrirDansPlans(coord: coord, nom: c.lieuExactAffiche, mode: mode)
    }

    private func ajusterTout() {
        let coords = geolocalises.compactMap { coordonneeCarte(for: $0) }
        guard !coords.isEmpty else { return }
        if coords.count == 1 {
            withAnimation(.snappy) {
                position = .region(MKCoordinateRegion(center: coords[0], span: MKCoordinateSpan(latitudeDelta: 1.5, longitudeDelta: 1.5)))
            }
            return
        }
        let lats = coords.map(\.latitude)
        let lons = coords.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return }
        let latDelta = min(max((maxLat - minLat) * 1.5, 2.5), 140)
        let lonDelta = min(max((maxLon - minLon) * 1.5, 2.5), 300)
        withAnimation(KargoAnim.camera(reduceMotion)) {
            position = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2 - latDelta * 1.6 * 0.08, longitude: (minLon + maxLon) / 2),
                span: MKCoordinateSpan(latitudeDelta: min(latDelta * 1.6, 160), longitudeDelta: lonDelta)
            ))
        }
    }
}
