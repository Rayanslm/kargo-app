import SwiftUI
import MapKit

struct CarteColisView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var estPaysageCompact: Bool { verticalSizeClass == .compact }
    private var estIPad: Bool { horizontalSizeClass == .regular && verticalSizeClass == .regular }
    private var estCaptureCarteCI: Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--screenshot-tab"), i + 1 < args.count else { return false }
        return args[i + 1] == "carte"
    }
    private var largeurMaxCarte: CGFloat { estPaysageCompact ? 300 : (estIPad ? 330 : 368) }
    private var hauteurMaxCarte: CGFloat? { estPaysageCompact ? 96 : (estIPad ? 124 : nil) }

    @State private var position: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 46.8, longitude: 2.4),
            span: MKCoordinateSpan(latitudeDelta: 11, longitudeDelta: 11)
        )
    )
    @State private var selectionId: UUID?
    @State private var positionsColisAnimees: [UUID: CLLocationCoordinate2D] = [:]
    @State private var positionsLivreurAnimees: [UUID: CLLocationCoordinate2D] = [:]
    @State private var animationPositionsTask: Task<Void, Never>?
    @State private var ouvrirDetailId: UUID?
    @State private var locationManager = KargoLocationManager.shared
    @Namespace private var carteScope

    private var geolocalises: [Colis] {
        store.colisActifs.filter { $0.coordonneeActuelle != nil || $0.suiviLivreur?.coordonnee != nil }
    }

    private var colisSelectionne: Colis? {
        guard let selectionId else { return geolocalises.first }
        return geolocalises.first { $0.id == selectionId }
    }

    private var indexSelectionne: Int {
        guard let id = selectionId, let idx = geolocalises.firstIndex(where: { $0.id == id }) else { return 0 }
        return idx
    }

    private var signaturePositions: String {
        geolocalises.map { c in
            let colis = c.coordonneeActuelle
            let livreur = c.suiviLivreur?.coordonnee
            return "\(c.id.uuidString):\(colis?.latitude ?? 0),\(colis?.longitude ?? 0):\(livreur?.latitude ?? 0),\(livreur?.longitude ?? 0)"
        }.joined(separator: "|")
    }

    private func synchroniserPositions(initial: Bool) {
        var ciblesColis: [UUID: CLLocationCoordinate2D] = [:]
        var ciblesLivreur: [UUID: CLLocationCoordinate2D] = [:]
        for c in geolocalises {
            if let coord = c.coordonneeActuelle { ciblesColis[c.id] = coord }
            if let coord = c.suiviLivreur?.coordonnee { ciblesLivreur[c.id] = coord }
        }

        animationPositionsTask?.cancel()
        guard !initial, !reduceMotion, !KargoAnim.estEnTestUI else {
            positionsColisAnimees = ciblesColis
            positionsLivreurAnimees = ciblesLivreur
            return
        }

        let departsColis = positionsColisAnimees
        let departsLivreur = positionsLivreurAnimees
        animationPositionsTask = Task { @MainActor in
            let nombreImages = 24
            for image in 1...nombreImages {
                guard !Task.isCancelled else { return }
                let brut = Double(image) / Double(nombreImages)
                let progression = brut * brut * (3 - 2 * brut)

                for (id, cible) in ciblesColis {
                    let depart = departsColis[id] ?? cible
                    positionsColisAnimees[id] = CLLocationCoordinate2D(
                        latitude: depart.latitude + (cible.latitude - depart.latitude) * progression,
                        longitude: depart.longitude + (cible.longitude - depart.longitude) * progression
                    )
                }
                for (id, cible) in ciblesLivreur {
                    let depart = departsLivreur[id] ?? cible
                    positionsLivreurAnimees[id] = CLLocationCoordinate2D(
                        latitude: depart.latitude + (cible.latitude - depart.latitude) * progression,
                        longitude: depart.longitude + (cible.longitude - depart.longitude) * progression
                    )
                }

                if image < nombreImages {
                    try? await Task.sleep(for: .milliseconds(45))
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Map(position: $position, scope: carteScope) {
                ForEach(geolocalises) { c in
                    let route = c.itineraire
                    let isSelected = selectionId == nil || selectionId == c.id
                    if route.count >= 2 {
                        let couleurRoute = c.statut == .exception ? KargoPalette.carmin : KargoPalette.encre
                        MapPolyline(coordinates: route)
                            .stroke(
                                couleurRoute.opacity(isSelected ? 0.86 : 0.26),
                                style: StrokeStyle(lineWidth: isSelected ? 3.0 : 1.8, lineCap: .round, lineJoin: .round, dash: [6, 5])
                            )
                    }

                    if selectionId == c.id && route.count >= 2 {
                        ForEach(Array(route.enumerated()), id: \.offset) { idx, pt in
                            if idx < route.count - 1 {
                                Annotation("", coordinate: pt) {
                                    Circle()
                                        .fill(KargoPalette.encre.opacity(0.8))
                                        .frame(width: 8, height: 8)
                                }
                            }
                        }
                    }

                    if let coord = c.coordonneeActuelle {
                        let estRelaisPin = c.coordonneePointRelais != nil && (c.statut == .outForDelivery || c.aUnCodeRetrait)
                        Annotation("", coordinate: positionsColisAnimees[c.id] ?? coord, anchor: .center) {
                            Button {
                                KargoHaptics.selection()
                                selectionId = c.id
                                centrerPrecisement(c)
                            } label: {
                                ZStack {
                                    if selectionId == c.id && !reduceMotion && !KargoAnim.estEnTestUI {
                                        HaloPulse(couleur: KargoPalette.encre)
                                    }
                                    Circle()
                                        .fill(c.statut == .exception ? KargoPalette.carmin : KargoPalette.encre)
                                        .frame(width: 30, height: 30)
                                        .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                                    Image(systemName: estRelaisPin ? "lock.open.fill" : c.transporteur.symbole)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(c.statut == .exception ? .white : KargoPalette.encreInverse)
                                }
                                .scaleEffect(selectionId == c.id ? 1.18 : 1.0)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(.circle)
                                .animation(KargoAnim.interaction(reduceMotion), value: selectionId)
                                .accessibilityLabel(Text("\(c.nom), \(c.lieuExactAffiche)"))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let drvCoord = c.suiviLivreur?.coordonnee {
                        Annotation("Livreur · \(c.nom)", coordinate: positionsLivreurAnimees[c.id] ?? drvCoord, anchor: .center) {
                            Button {
                                KargoHaptics.selection()
                                selectionId = c.id
                                withAnimation(.snappy) {
                                    position = .region(MKCoordinateRegion(
                                        center: drvCoord,
                                        span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
                                    ))
                                }
                            } label: {
                                ZStack {
                                    if !reduceMotion && !KargoAnim.estEnTestUI {
                                        HaloPulse(couleur: KargoPalette.emeraude)
                                    }
                                    Circle()
                                        .fill(KargoPalette.emeraude)
                                        .frame(width: 32, height: 32)
                                        .shadow(color: .black.opacity(0.24), radius: 5, y: 2)
                                    Image(systemName: "box.truck.fill")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.white)
                                }
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(.circle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted))
            .mapControls { MapCompass().mapControlVisibility(.hidden) }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                panneauBas
                    .padding(.bottom, 10)
            }
            .ignoresSafeArea(edges: .top)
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
            .onAppear { synchroniserPositions(initial: true) }
            .onChange(of: signaturePositions) { _, _ in synchroniserPositions(initial: false) }
            .onDisappear { animationPositionsTask?.cancel() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $ouvrirDetailId) { id in
                ColisDetailView(colisId: id)
            }
            .onAppear {
                locationManager.rafraichirSiAutorise()
                if estCaptureCarteCI, selectionId == nil, let premier = geolocalises.first {
                    selectionId = premier.id
                    centrerTrajet(premier)
                } else if !geolocalises.isEmpty && selectionId == nil {
                    ajusterTout()
                }
            }
        }
    }

    // MARK: - HUD supérieur gauche Liquid Glass

    private var hudSuperieurGauche: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(KargoPalette.emeraude)
                .frame(width: 8, height: 8)
            Text(geolocalises.count == 1 ? "1 colis localisé" : "\(geolocalises.count) colis localisés")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
            if geolocalises.count > 1, selectionId != nil {
                Text("· \(indexSelectionne + 1)/\(geolocalises.count)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .kargoGlassCapsule(interactive: false)
    }

    // MARK: - Panneau bas & Carrousel flottant

    @ViewBuilder
    private var panneauBas: some View {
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
            .kargoGlassCard(cornerRadius: KargoRayon.primaire)
            .padding()
        } else {
            VStack(spacing: 8) {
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
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .kargoGlassCapsule(interactive: true)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: 12) {
                        ForEach(geolocalises) { c in
                            carteCarrousel(c)
                                .containerRelativeFrame(.horizontal) { length, _ in
                                    min(max(length - 32, 260), largeurMaxCarte)
                                }
                                .frame(maxHeight: selectionId == c.id ? nil : hauteurMaxCarte, alignment: .top)
                                .id(c.id)
                        }
                    }
                    .padding(.vertical, 2)
                    .scrollTargetLayout()
                }
                .scrollClipDisabled(true)
                .fixedSize(horizontal: false, vertical: true)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $selectionId, anchor: .center)
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .animation(KargoAnim.layout(reduceMotion), value: selectionId)
                .onChange(of: selectionId) { _, newId in
                    guard let newId, let c = geolocalises.first(where: { $0.id == newId }) else { return }
                    KargoHaptics.selection()
                    centrerTrajet(c)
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
        guard let coord = c.suiviLivreur?.coordonnee ?? c.coordonneeActuelle else { return }
        KargoHaptics.impact(.light)
        let spanValue: Double = (c.coordonneePointRelais != nil || c.statut == .outForDelivery) ? 0.008 : 0.08
        withAnimation(.snappy) {
            position = .region(MKCoordinateRegion(
                center: coord,
                span: MKCoordinateSpan(latitudeDelta: spanValue, longitudeDelta: spanValue)
            ))
        }
    }

    private func centrerTrajet(_ c: Colis) {
        let route = c.itineraire
        if route.count >= 2 {
            let lats = route.map(\.latitude)
            let lons = route.map(\.longitude)
            guard let minLat = lats.min(), let maxLat = lats.max(),
                  let minLon = lons.min(), let maxLon = lons.max() else { return }
            let latDelta = min(max((maxLat - minLat) * 1.4, 0.3), 140)
            let lonDelta = min(max((maxLon - minLon) * 1.4, 0.3), 300)
            withAnimation(KargoAnim.camera(reduceMotion)) {
                position = .region(MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2 - latDelta * 1.6 * 0.08, longitude: (minLon + maxLon) / 2),
                    span: MKCoordinateSpan(latitudeDelta: min(latDelta * 1.6, 160), longitudeDelta: lonDelta)
                ))
            }
        } else {
            centrerPrecisement(c)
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
    private func carteCarrousel(_ c: Colis) -> some View {
        let estActif = selectionId == c.id
        let estRelaisPrecis = c.coordonneePointRelais != nil
        let couleurTransporteur = KargoPalette.couleurTransporteur(c.transporteurId, fallback: c.statut.couleur)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                KargoCarrierMonogram(
                    transporteur: c.transporteur,
                    couleurAccent: couleurTransporteur,
                    taille: 38,
                    estLive: c.statut == .outForDelivery
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(c.nom)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("\(c.transporteur.nom) · \(c.dateDernierePosition.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).hour().minute()))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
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
                if c.statut == .outForDelivery, let drv = c.suiviLivreur, drv.aInfosUtiles {
                    Text(drv.arretsRestants.map { "\($0) arr." } ?? "Live")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(KargoPalette.surfaceSubtile, in: .capsule)
                }
            }

            if !estPaysageCompact {
                KargoMiniRail(progression: c.progression, couleur: c.statut.couleur)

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
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    if let eta = c.compteAReboursETA {
                        Text(eta)
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(c.statut.couleur)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                    }
                }
            }

            if estActif && !estPaysageCompact && !estIPad {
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
        .kargoGlassCard(cornerRadius: KargoRayon.secondaire, interactive: true)
        .overlay(
            RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous)
                .strokeBorder(estActif ? KargoPalette.encre.opacity(0.45) : Color.clear, lineWidth: 1.2)
        )
        .onTapGesture {
            KargoHaptics.selection()
            if estActif {
                ouvrirDetailId = c.id
            } else {
                selectionId = c.id
            }
        }
    }

    private func ouvrirDansPlans(_ c: Colis, mode: ModeTrajet = .pied) {
        guard let coord = c.coordonneeActuelle else { return }
        KargoLocationManager.ouvrirDansPlans(coord: coord, nom: c.lieuExactAffiche, mode: mode)
    }

    private func ajusterTout() {
        let coords = geolocalises.compactMap { $0.suiviLivreur?.coordonnee ?? $0.coordonneeActuelle }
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

/// Anneau fin unique qui pulse derrière le pin sélectionné (désactivé si Réduire les animations).
private struct HaloPulse: View {
    let couleur: Color
    @State private var anime = false
    var body: some View {
        Circle()
            .stroke(couleur.opacity(0.45), lineWidth: 1.5)
            .frame(width: 30, height: 30)
            .scaleEffect(anime ? 1.9 : 1.0)
            .opacity(anime ? 0.0 : 0.55)
            .allowsHitTesting(false)
            .onAppear {
                guard !KargoRuntime.estModeUITest else { return }
                withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { anime = true }
            }
    }
}
