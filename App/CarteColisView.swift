import SwiftUI
import MapKit

struct CarteColisView: View {
    @Environment(KargoStore.self) private var store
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
        store.colisActifs.filter { $0.coordonneeActuelle != nil }
    }

    private var colisSelectionne: Colis? {
        guard let selectionId else { return geolocalises.first }
        return geolocalises.first { $0.id == selectionId }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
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
                            Annotation("", coordinate: coord, anchor: .bottom) {
                                Button {
                                    KargoHaptics.selection()
                                    selectionId = c.id
                                    centrerPrecisement(c)
                                } label: {
                                    VStack(spacing: 4) {
                                        if selectionId == c.id {
                                            VStack(spacing: 1) {
                                                Text(c.lieuExactAffiche)
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text(c.dateDernierePosition.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated).hour().minute()))
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .glassEffect(.regular, in: .capsule)
                                        }
                                        ZStack {
                                            Circle()
                                                .fill(c.statut.couleur.opacity(selectionId == c.id ? 0.32 : 0.16))
                                                .frame(width: selectionId == c.id ? 54 : 40, height: selectionId == c.id ? 54 : 40)
                                            Circle()
                                                .fill(estRelaisPin ? Color.accentColor : c.statut.couleur)
                                                .frame(width: selectionId == c.id ? 36 : 28, height: selectionId == c.id ? 36 : 28)
                                                .overlay(Circle().stroke(.white, lineWidth: 2.5))
                                            Image(systemName: estRelaisPin ? "lock.open.fill" : c.transporteur.symbole)
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .animation(.snappy, value: selectionId)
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
                .ignoresSafeArea(edges: .top)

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
                    .kargoGlassCard(cornerRadius: 24)
                    .padding()
                    .padding(.bottom, 24)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(geolocalises) { c in
                                    let estActif = selectionId == c.id
                                    let estRelaisPrecis = c.coordonneePointRelais != nil
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Image(systemName: estRelaisPrecis && c.aUnCodeRetrait ? "lock.open.fill" : c.transporteur.symbole)
                                                .foregroundStyle(.white)
                                                .frame(width: 30, height: 30)
                                                .background(c.statut.couleur, in: .rect(cornerRadius: 9, style: .continuous))
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(c.nom)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text("\(c.transporteur.nom) · \(c.dateDernierePosition.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).hour().minute()))")
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            if estRelaisPrecis {
                                                Image(systemName: "mappin.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(Color.accentColor)
                                            }
                                        }
                                        ProgressView(value: min(max(c.progression, 0.05), 1.0))
                                            .tint(c.statut.couleur)
                                        HStack {
                                            Text(c.lieuExactAffiche)
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                            Spacer()
                                            if estActif, let coord = c.coordonneeActuelle,
                                               let dist = locationManager.distanceFormatee(vers: coord) {
                                                Label(dist, systemImage: "location.fill")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(Color.accentColor)
                                                    .lineLimit(1)
                                            }
                                            if let eta = c.compteAReboursETA {
                                                Text(eta)
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(c.statut.couleur)
                                                    .lineLimit(1)
                                            }
                                        }
                                        if estActif {
                                            HStack(spacing: 8) {
                                                Button {
                                                    centrerPrecisement(c)
                                                } label: {
                                                    Label("Zoom", systemImage: "scope")
                                                        .font(.caption.weight(.semibold))
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)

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
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)

                                                Button {
                                                    ouvrirDetailId = c.id
                                                } label: {
                                                    Label("Fiche", systemImage: "arrow.right.circle.fill")
                                                        .font(.caption.weight(.semibold))
                                                        .frame(maxWidth: .infinity)
                                                }
                                                .buttonStyle(.borderedProminent)
                                                .controlSize(.small)
                                            }
                                        }
                                    }
                                    .padding(14)
                                    .frame(width: 296)
                                    .kargoGlassCard(cornerRadius: 22, interactive: true)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                                            .stroke(estActif ? Color.accentColor : Color.clear, lineWidth: 2)
                                    )
                                    .id(c.id)
                                    .onTapGesture {
                                        KargoHaptics.selection()
                                        if estActif {
                                            ouvrirDetailId = c.id
                                        } else {
                                            selectionId = c.id
                                            centrerTrajet(c)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal)
                            .padding(.bottom, 16)
                        }
                        .onChange(of: selectionId) { _, newId in
                            if let newId {
                                withAnimation(.snappy) {
                                    proxy.scrollTo(newId, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                VStack(alignment: .trailing, spacing: 8) {
                    MapCompass(scope: carteScope)
                    MapScaleView(scope: carteScope)
                }
                .padding(.top, 8)
                .padding(.trailing, 12)
            }
            .mapScope(carteScope)
            .navigationTitle("Carte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !geolocalises.isEmpty {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if let sel = colisSelectionne {
                            Button {
                                centrerPrecisement(sel)
                            } label: {
                                Image(systemName: "scope")
                            }
                            .accessibilityLabel("Centrer précisément")
                        }
        Button {
                            KargoHaptics.impact(.light)
                            locationManager.rafraichirSiAutorise()
                            withAnimation(.snappy) {
                                position = .userLocation(fallback: position)
                            }
                        } label: {
                            Image(systemName: "location")
                        }
                        .accessibilityLabel("Ma position")
                        Button {
                            KargoHaptics.impact(.light)
                            selectionId = nil
                            ajusterTout()
                        } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                        }
                        .accessibilityLabel("Tout afficher")
                    }
                }
            }
            .navigationDestination(item: $ouvrirDetailId) { id in
                ColisDetailView(colisId: id)
            }
            .onAppear {
                locationManager.rafraichirSiAutorise()
                if !geolocalises.isEmpty && selectionId == nil {
                    ajusterTout()
                }
            }
        }
    }

    private func centrerPrecisement(_ c: Colis) {
        guard let coord = c.coordonneeActuelle else { return }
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
            withAnimation(.snappy) {
                position = .region(MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
                    span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
                ))
            }
        } else {
            centrerPrecisement(c)
        }
    }

    private func ouvrirDansPlans(_ c: Colis, mode: ModeTrajet = .pied) {
        guard let coord = c.coordonneeActuelle else { return }
        KargoLocationManager.ouvrirDansPlans(coord: coord, nom: c.lieuExactAffiche, mode: mode)
    }

    private func ajusterTout() {
        let coords = geolocalises.compactMap(\.coordonneeActuelle)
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
        withAnimation(.snappy) {
            position = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
                span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
            ))
        }
    }
}
