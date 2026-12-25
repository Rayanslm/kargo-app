import SwiftUI
import MapKit

struct CarteColisView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Paysage iPhone : carrousel compact pour garder un maximum de carte visible.
    private var estPaysageCompact: Bool { verticalSizeClass == .compact }
    private var estIPad: Bool { horizontalSizeClass == .regular && verticalSizeClass == .regular }
    private var estCaptureCarteCI: Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--screenshot-tab"), i + 1 < args.count else { return false }
        return args[i + 1] == "carte"
    }
    private var largeurMaxCarte: CGFloat { estPaysageCompact ? 300 : (estIPad ? 320 : 360) }
    private var hauteurMaxCarte: CGFloat? { estPaysageCompact ? 92 : (estIPad ? 118 : nil) }
    @State private var position: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 46.8, longitude: 2.4),
            span: MKCoordinateSpan(latitudeDelta: 11, longitudeDelta: 11)
        )
    )
    @State private var selectionId: UUID?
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

    var body: some View {
        NavigationStack {
                Map(position: $position, scope: carteScope) {
                    ForEach(geolocalises) { c in
                        let route = c.itineraire
                        let isSelected = selectionId == nil || selectionId == c.id
                        if route.count >= 2 {
                            MapPolyline(coordinates: route)
                                .stroke(
                                    c.statut.couleur.opacity(isSelected ? 0.92 : 0.28),
                                    style: StrokeStyle(lineWidth: isSelected ? 4.5 : 2.5, lineCap: .round, lineJoin: .round, dash: [8, 6])
                                )
                        }
                        // Étapes intermédiaires
                        if selectionId == c.id && route.count >= 2 {
                            ForEach(Array(route.enumerated()), id: \.offset) { idx, pt in
                                if idx < route.count - 1 {
                                    Annotation("", coordinate: pt) {
                                        Circle()
                                            .fill(Color.accentColor)
                                            .frame(width: 11, height: 11)
                                            .overlay(Circle().stroke(.white, lineWidth: 2))
                                    }
                                }
                            }
                        }
                        // Marqueur actuel (ou point relais précis)
                        if let coord = c.coordonneeActuelle {
                            let estRelaisPin = c.coordonneePointRelais != nil && (c.statut == .outForDelivery || c.aUnCodeRetrait)
                            Annotation("", coordinate: coord, anchor: .center) {
                                Button {
                                    KargoHaptics.selection()
                                    selectionId = c.id
                                    centrerPrecisement(c)
                                } label: {
                                    VStack(spacing: 4) {
                                        ZStack {
                                            if selectionId == c.id && !reduceMotion && !KargoAnim.estEnTestUI {
                                                HaloPulse(couleur: c.statut.couleur)
                                            }
                                            Circle()
                                                .fill(estRelaisPin ? Color.accentColor : c.statut.couleur)
                                                .frame(width: 28, height: 28)
                                                .overlay(Circle().stroke(.white, lineWidth: 2))
                                                .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                                            Image(systemName: estRelaisPin ? "lock.open.fill" : c.transporteur.symbole)
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                        .scaleEffect(selectionId == c.id ? 1.16 : 1.0)
                                    }
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(.circle)
                                    .animation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.30, extraBounce: 0.06), value: selectionId)
                                    .accessibilityLabel(Text("\(c.nom), \(c.lieuExactAffiche)"))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        // Marqueur GPS réel du livreur (uniquement si fourni par le transporteur)
                        if let drvCoord = c.suiviLivreur?.coordonnee {
                            Annotation("Livreur · \(c.nom)", coordinate: drvCoord, anchor: .center) {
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
                                            .frame(width: 30, height: 30)
                                            .overlay(Circle().stroke(.white, lineWidth: 2))
                                            .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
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
                .mapStyle(.standard(elevation: .realistic))
                // Aucun contrôle MapKit flottant : sous iOS 26, avec .ignoresSafeArea(edges: .top),
                // ils se plaçaient sous la barre d'état / la barre de navigation.
                .mapControls { MapCompass().mapControlVisibility(.hidden) }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    panneauBas
                        .padding(.bottom, 8)
                }
                .ignoresSafeArea(edges: .top)
            .overlay(alignment: .topTrailing) {
                VStack(alignment: .trailing, spacing: 12) {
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
                .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.82), value: selectionId)
                .onChange(of: selectionId) { _, newId in
                    guard let newId, let c = geolocalises.first(where: { $0.id == newId }) else { return }
                    KargoHaptics.selection()
                    centrerTrajet(c)
                }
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
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(spacing: 10) {
                                            Image(systemName: estRelaisPrecis && c.aUnCodeRetrait ? "lock.open.fill" : c.transporteur.symbole)
                                                .foregroundStyle(.white)
                                                .frame(width: 30, height: 30)
                                                .background(c.statut.couleur, in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(c.nom)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                                Text("\(c.transporteur.nom) · \(c.dateDernierePosition.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).hour().minute()))")
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                            }
                                            Spacer(minLength: 4)
                                            if estRelaisPrecis {
                                                Image(systemName: "mappin.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(Color.accentColor)
                                            }
                                            if c.statut == .outForDelivery, let drv = c.suiviLivreur, drv.aInfosUtiles {
                                                Text(drv.arretsRestants.map { "\($0) arr." } ?? "Live")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(KargoPalette.emeraude)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(KargoPalette.emeraude.opacity(0.16), in: .capsule)
                                            }
                                            if estActif {
                                                Image(systemName: "chevron.right")
                                                    .font(.footnote)
                                                    .foregroundStyle(.tertiary)
                                                    .accessibilityHidden(true)
                                            }
                                        }
                                        if !estPaysageCompact {
                                        ProgressView(value: min(max(c.progression, 0.05), 1.0))
                                            .tint(c.statut.couleur)
                                        HStack(spacing: 8) {
                                            Text(c.lieuExactAffiche)
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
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
                                                    .font(.caption2.weight(.semibold))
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
                                                .controlSize(.small)
                                                .fixedSize(horizontal: true, vertical: false)

                                                Button {
                                                    ouvrirDetailId = c.id
                                                } label: {
                                                    Label("Fiche", systemImage: "arrow.right.circle.fill")
                                                        .font(.caption.weight(.semibold))
                                                        .lineLimit(1)
                                                        .frame(maxWidth: .infinity)
                                                }
                                                .buttonStyle(.borderedProminent)
                                                .controlSize(.small)
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(estPaysageCompact ? 10 : 14)
                                    .kargoGlassCard(cornerRadius: KargoRayon.secondaire, interactive: true)
                                    .clipShape(RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous)
                                            .strokeBorder(estActif ? Color.accentColor : Color.clear, lineWidth: 2)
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
            .frame(width: 28, height: 28)
            .scaleEffect(anime ? 1.9 : 1.0)
            .opacity(anime ? 0.0 : 0.55)
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { anime = true }
            }
    }
}
