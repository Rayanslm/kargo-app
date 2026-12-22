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

    private var geolocalises: [Colis] {
        store.colisActifs.filter { $0.coordonneeActuelle != nil }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Map(position: $position) {
                    ForEach(geolocalises) { c in
                        let route = c.itineraire
                        let isSelected = selectionId == nil || selectionId == c.id
                        if route.count >= 2 {
                            MapPolyline(coordinates: route)
                                .stroke(
                                    c.statut.couleur.opacity(isSelected ? 0.9 : 0.35),
                                    style: StrokeStyle(lineWidth: isSelected ? 4 : 2.5, lineCap: .round, dash: [8, 6])
                                )
                        }
                        if let coord = c.coordonneeActuelle {
                            Annotation(c.nom, coordinate: coord) {
                                Button {
                                    selectionId = c.id
                                    centrerSur(c)
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(c.statut.couleur.opacity(selectionId == c.id ? 0.30 : 0.14))
                                            .frame(width: selectionId == c.id ? 52 : 38, height: selectionId == c.id ? 52 : 38)
                                        Circle()
                                            .fill(c.statut.couleur)
                                            .frame(width: selectionId == c.id ? 34 : 28, height: selectionId == c.id ? 34 : 28)
                                            .overlay(Circle().stroke(.white, lineWidth: 2.5))
                                        Image(systemName: c.transporteur.symbole)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                    .animation(.snappy, value: selectionId)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .mapStyle(.standard(elevation: .realistic))
                .mapControls {
                    MapCompass()
                    MapScaleView()
                    MapUserLocationButton()
                }
                .ignoresSafeArea(edges: .top)

                if geolocalises.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "map")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("Aucun colis géolocalisé")
                            .font(.headline)
                        Text("Les étapes contenant une ville s'affichent ici grâce à OpenStreetMap.")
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
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Image(systemName: c.transporteur.symbole)
                                                .foregroundStyle(.white)
                                                .frame(width: 30, height: 30)
                                                .background(c.statut.couleur, in: .rect(cornerRadius: 9, style: .continuous))
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(c.nom)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text(c.transporteur.nom)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                        }
                                        ProgressView(value: min(max(c.progression, 0.05), 1.0))
                                            .tint(c.statut.couleur)
                                        HStack {
                                            Text(c.lieuActuel.isEmpty ? c.statut.libelle : c.lieuActuel)
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                            Spacer()
                                            if let eta = c.etaTexte, !eta.isEmpty {
                                                Text(eta)
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(c.statut.couleur)
                                                    .lineLimit(1)
                                            }
                                        }
                                        if estActif {
                                            Button {
                                                ouvrirDetailId = c.id
                                            } label: {
                                                Label("Voir la fiche", systemImage: "arrow.right.circle.fill")
                                                    .font(.caption.weight(.semibold))
                                                    .frame(maxWidth: .infinity)
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .controlSize(.small)
                                        }
                                    }
                                    .padding(14)
                                    .frame(width: 276)
                                    .kargoGlassCard(cornerRadius: 22, interactive: true)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                                            .stroke(estActif ? Color.accentColor : Color.clear, lineWidth: 2)
                                    )
                                    .id(c.id)
                                    .onTapGesture {
                                        if estActif {
                                            ouvrirDetailId = c.id
                                        } else {
                                            selectionId = c.id
                                            centrerSur(c)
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
            .navigationTitle("Carte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !geolocalises.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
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
                if !geolocalises.isEmpty && selectionId == nil {
                    ajusterTout()
                }
            }
        }
    }

    private func centrerSur(_ c: Colis) {
        let route = c.itineraire
        if route.count >= 2 {
            let lats = route.map(\.latitude)
            let lons = route.map(\.longitude)
            guard let minLat = lats.min(), let maxLat = lats.max(),
                  let minLon = lons.min(), let maxLon = lons.max() else { return }
            let latDelta = min(max((maxLat - minLat) * 1.4, 0.8), 140)
            let lonDelta = min(max((maxLon - minLon) * 1.4, 0.8), 300)
            withAnimation(.snappy) {
                position = .region(MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
                    span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
                ))
            }
        } else if let coord = c.coordonneeActuelle {
            withAnimation(.snappy) {
                position = .region(MKCoordinateRegion(
                    center: coord,
                    span: MKCoordinateSpan(latitudeDelta: 1.2, longitudeDelta: 1.2)
                ))
            }
        }
    }

    private func ajusterTout() {
        let coords = geolocalises.compactMap(\.coordonneeActuelle)
        guard !coords.isEmpty else { return }
        if coords.count == 1 {
            withAnimation(.snappy) {
                position = .region(MKCoordinateRegion(center: coords[0], span: MKCoordinateSpan(latitudeDelta: 2, longitudeDelta: 2)))
            }
            return
        }
        let lats = coords.map(\.latitude)
        let lons = coords.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return }
        let latDelta = min(max((maxLat - minLat) * 1.5, 4), 140)
        let lonDelta = min(max((maxLon - minLon) * 1.5, 4), 300)
        withAnimation(.snappy) {
            position = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
                span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
            ))
        }
    }
}
