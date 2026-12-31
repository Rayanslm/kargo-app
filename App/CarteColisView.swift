import SwiftUI
import MapKit

enum KargoCarteFiltre: String, CaseIterable, Identifiable {
    case tous, aRetirer, enTransit
    var id: String { rawValue }
    var libelle: String {
        switch self { case .tous: return "Tous"; case .aRetirer: return "À retirer"; case .enTransit: return "En transit" }
    }
    func inclut(statut: StatutColis, estDisponibleRetrait: Bool, aUnCodeRetrait: Bool) -> Bool {
        switch self {
        case .tous: return true
        case .aRetirer: return estDisponibleRetrait || aUnCodeRetrait || statut == .readyForPickup
        case .enTransit: return statut == .inTransit || statut == .outForDelivery
        }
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
    @State private var filtreCarte: KargoCarteFiltre = .tous
    @State private var selectionCarteId: UUID?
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

    private var geolocalises: [Colis] {
        store.colisActifs.filter {
            coordonneeCarte(for: $0) != nil && filtreCarte.inclut(
                statut: $0.statutEffectif,
                estDisponibleRetrait: $0.estDisponibleRetrait,
                aUnCodeRetrait: $0.aUnCodeRetrait
            )
        }
    }

    /// Prépare les groupes une seule fois par rendu de la vue, plutôt que dans chaque annotation MapKit.
    /// Le seuil ne change qu'à la fin d'un geste de caméra : aucun recalcul quadratique pendant le zoom.
    private var clustersParColis: [UUID: [Colis]] {
        let items = geolocalises
        let positions = Dictionary(uniqueKeysWithValues: items.compactMap { colis in
            coordonneeCarte(for: colis).map { (colis.id, $0) }
        })
        let seuil = min(max(spanCarte * 5_000, 85), 50_000)
        var visites = Set<UUID>()
        var groupes: [UUID: [Colis]] = [:]

        for colis in items where !visites.contains(colis.id) {
            guard let position = positions[colis.id] else { continue }
            let origine = CLLocation(latitude: position.latitude, longitude: position.longitude)
            let groupe = items.filter { autre in
                guard let coord = positions[autre.id] else { return false }
                return origine.distance(from: CLLocation(latitude: coord.latitude, longitude: coord.longitude)) <= seuil
            }
            groupes[colis.id] = groupe
            visites.formUnion(groupe.map(\.id))
        }
        return groupes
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

    /// Cadre tous les points connus du colis autour de sa position courante.
    /// La caméra suit le GPS tout en gardant visibles l'origine, les scans et le relais.
    private func regionSuivi(for colis: Colis, centre: CLLocationCoordinate2D) -> MKCoordinateRegion {
        let points = colis.itineraire + [centre] + [colis.coordonneePointRelais].compactMap { $0 }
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

    private var indexSelectionne: Int {
        guard let id = selectionId, let idx = geolocalises.firstIndex(where: { $0.id == id }) else { return 0 }
        return idx
    }

    var body: some View {
        let clusters = clustersParColis
        NavigationStack {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: scenePhase != .active || reduceMotion || estCaptureCarteCI)) { horloge in
            Map(position: $position, scope: carteScope) {
                ForEach(geolocalises) { c in
                    let route = c.itineraire
                    let isSelected = selectionCarteId == nil || selectionCarteId == c.id
                    let coordonneeAffichee = coordonneeAffichee(for: c, aLaDate: horloge.date)
                    let gpsLivreurFiable: CLLocationCoordinate2D? = {
                        guard c.afficheSuiviLivreur, let suivi = c.suiviLivreur,
                              let coord = suivi.coordonnee,
                              let date = suivi.dernierePositionDate,
                              Date().timeIntervalSince(date) >= 0,
                              Date().timeIntervalSince(date) <= 20 * 60 else { return nil }
                        return coord
                    }()
                    let positionGPSAnimee: CLLocationCoordinate2D? = {
                        guard c.id == selectedColisID, gpsLivreurFiable != nil else { return gpsLivreurFiable }
                        return coordonneeAffichee
                    }()
                    let segments = RouteColisPresentation(
                        route: route,
                        positionGPS: positionGPSAnimee,
                        destinationRelais: c.coordonneePointRelais
                    )
                    if segments.parcouru.count >= 2 {
                        MapPolyline(coordinates: segments.parcouru)
                            .stroke(
                                KargoPalette.accent.opacity(isSelected ? 0.92 : 0.28),
                                style: StrokeStyle(lineWidth: isSelected ? 4.5 : 2.5, lineCap: .round, lineJoin: .round)
                            )
                    }
                    if segments.restant.count >= 2 {
                        MapPolyline(coordinates: segments.restant)
                            .stroke(
                                Color.secondary.opacity(isSelected ? 0.58 : 0.22),
                                style: StrokeStyle(lineWidth: isSelected ? 3 : 2, lineCap: .round, lineJoin: .round, dash: [3, 7])
                            )
                    }

                    let cluster = clusters[c.id] ?? [c]
                    if let coord = coordonneeAffichee, cluster.first?.id == c.id {
                        let estRelaisPin = c.coordonneePointRelais != nil && (c.statutEffectif == .outForDelivery || c.aUnCodeRetrait)
                        Annotation("", coordinate: coord, anchor: .center) {
                            Button {
                                KargoHaptics.selection()
                                let indexActuel = cluster.firstIndex(where: { $0.id == selectionId }) ?? -1
                                let prochain = cluster[(indexActuel + 1) % cluster.count]
                                selectionId = prochain.id
                                selectionCarteId = prochain.id
                            } label: {
                                KargoParcelMapMarker(
                                    symbol: estRelaisPin ? "lock.open.fill" : c.symboleVehiculeCarte,
                                    accent: c.statutEffectif == .exception ? KargoPalette.carmin : (estRelaisPin ? KargoPalette.accent : c.statutEffectif.couleur),
                                    selected: selectedColisID == c.id,
                                    size: 34,
                                    mode: estRelaisPin ? nil : c.modeTransportCarte
                                )
                                .scaleEffect(selectionCarteId == c.id ? 1.08 : 1.0)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(.circle)
                                .animation(KargoAnim.interaction(reduceMotion), value: selectionCarteId)
                                .accessibilityLabel(Text("\(c.nom), \(c.lieuExactAffiche)"))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let drvCoord = gpsLivreurFiable {
                        Annotation("Livreur · \(c.nom)", coordinate: drvCoord, anchor: .center) {
                            Button {
                                KargoHaptics.selection()
                                selectionId = c.id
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
                                    selected: selectedColisID == c.id,
                                    size: 34,
                                    mode: .camion
                                )
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(.circle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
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
            .ignoresSafeArea(edges: .top)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                panneauBas(date: horloge.date)
                    .padding(.bottom, 10)
            }
            .overlay(alignment: .topLeading) {
                if !geolocalises.isEmpty {
                    hudSuperieurGauche
                        .padding(.top, 8)
                        .padding(.leading, 16)
                }
            }
            .overlay(alignment: .topTrailing) {
                VStack(alignment: .trailing, spacing: 10) {
                    if !geolocalises.isEmpty {
                        GlassEffectContainer(spacing: 8) {
                            VStack(spacing: 8) {
                                boutonCluster("list.bullet.rectangle.portrait", label: "Mode Tournée") { afficherTournee = true }
                                if let sel = colisSelectionne, selectionId != nil {
                                    boutonCluster("scope", label: "Centrer précisément") { centrerPrecisement(sel) }
                                }
                                boutonCluster("location", label: "Ma position") {
                                    locationManager.rafraichirSiAutorise()
                                    withAnimation(.snappy) { position = .userLocation(fallback: position) }
                                }
                                boutonCluster("arrow.up.left.and.arrow.down.right", label: "Tout afficher") {
                                    selectionId = nil
                                    ajusterTout()
                                }
                            }
                        }
                    }
                    MapCompass(scope: carteScope)
                    MapScaleView(scope: carteScope)
                }
                .padding(.top, 8)
                .padding(.trailing, 16)
            }
            .mapScope(carteScope)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $ouvrirDetailId) { id in
                ColisDetailView(colisId: id)
            }
            .sheet(isPresented: $afficherTournee) {
                TourneeRelaisView()
            }
            .onDisappear {
                mapSelectionTask?.cancel()
            }
            .onChange(of: filtreCarte) { _, _ in
                mapSelectionTask?.cancel()
                if let id = selectionId, !geolocalises.contains(where: { $0.id == id }) {
                    selectionId = geolocalises.first?.id
                    selectionCarteId = geolocalises.first?.id
                }
                if geolocalises.isEmpty { selectionId = nil; selectionCarteId = nil }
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
        HStack(spacing: 8) {
            Image(systemName: "shippingbox.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Text(geolocalises.count == 1 ? "1 colis localisé" : "\(geolocalises.count) colis localisés")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .kargoGlassCapsule(interactive: false)
    }

    // MARK: - Panneau bas & Carrousel flottant

    @ViewBuilder
    private func panneauBas(date: Date) -> some View {
        VStack(spacing: 12) {
            // Le filtre reste toujours visible, même si le filtre sélectionné ne renvoie
            // aucun colis : l'utilisateur peut revenir à « Tous » sans quitter la carte.
            Picker("Filtrer les colis", selection: $filtreCarte) {
                ForEach(KargoCarteFiltre.allCases) { filtre in
                    Text(filtre.libelle).tag(filtre)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("map-parcel-filter")
            .padding(.horizontal, 16)
            .onChange(of: filtreCarte) { _, _ in
                mapSelectionTask?.cancel()
                let premierId = geolocalises.first?.id
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                    selectionId = premierId
                    selectionCarteId = premierId
                }
            }

            if geolocalises.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "map")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text(filtreCarte == .tous ? "Aucun colis géolocalisé" : "Aucun colis dans ce filtre")
                        .font(.headline)
                    Text(filtreCarte == .tous
                         ? "Les étapes contenant une ville ou une adresse de point relais s'affichent ici avec précision."
                         : "Choisis un autre filtre pour afficher les colis correspondants.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .kargoGlassCard(cornerRadius: KargoRayon.primaire)
                .padding(.horizontal, 16)
            } else {
                if geolocalises.count > 1 && !estPaysageCompact {
                    HStack(spacing: 6) {
                        Button {
                            naviguerCarrousel(delta: -1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.caption2.weight(.bold))
                                .frame(width: 28, height: 28)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Colis précédent sur la carte")

                        Text("\(indexSelectionne + 1) / \(geolocalises.count)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.primary)
                            .contentTransition(.numericText(value: Double(indexSelectionne + 1)))
                            .frame(minWidth: 38)

                        Button {
                            naviguerCarrousel(delta: 1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                                .frame(width: 28, height: 28)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Colis suivant sur la carte")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .padding(.bottom, 2)
                    .kargoGlassCapsule(interactive: true)
                }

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
    }

    private func naviguerCarrousel(delta: Int) {
        guard !geolocalises.isEmpty else { return }
        KargoHaptics.selection()
        let next = (indexSelectionne + delta + geolocalises.count) % geolocalises.count
        withAnimation(KargoAnim.interaction(reduceMotion)) {
            selectionId = geolocalises[next].id
        }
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
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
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
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .truncationMode(.tail)
                    Text("\(c.transporteur.nom) · \(c.dateDernierePosition.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).hour().minute()))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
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
                if c.aUnCodeRetrait {
                    Label("PIN", systemImage: "key.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(KargoPalette.emeraude)
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(KargoPalette.emeraude.opacity(0.12), in: Capsule())
                        .accessibilityLabel("Code PIN de retrait disponible")
                }
                if estRelaisPrecis {
                    Image(systemName: "mappin.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if c.statutEffectif == .outForDelivery, let drv = c.suiviLivreur, drv.aInfosUtiles {
                    Text(drv.arretsRestants.map { "\($0) arr." } ?? "Live")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(KargoPalette.surfaceSubtile, in: .capsule)
                }
            }

            if !estPaysageCompact {
                KargoMiniRail(progression: progressionAffichee(for: c, aLaDate: date), couleur: c.statutEffectif.couleur)

                HStack(spacing: 8) {
                    Text(c.lieuExactAffiche)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                    if estActif, let coord = c.coordonneeActuelle,
                       let dist = locationManager.distanceFormatee(vers: coord) {
                        Label(dist, systemImage: "location.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(KargoPalette.accent)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    if let eta = c.compteAReboursETA {
                        Text(eta)
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(c.statutEffectif.couleur)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                    }
                }
                .frame(height: 20, alignment: .center)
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
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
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
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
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
                            .foregroundStyle(KargoPalette.encreInverse)
                            .background(KargoPalette.encre, in: .capsule)
                    }
                    .buttonStyle(.plain)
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
