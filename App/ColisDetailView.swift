import SwiftUI
import MapKit
import UIKit

struct ColisDetailView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let colisId: UUID

    @State private var afficherSafari = false
    @State private var afficherRenommer = false
    @State private var nouveauNom = ""
    @State private var positionCarte: MapCameraPosition = .automatic
    @State private var copieOk = false
    @State private var liveManager = LiveActivityManager.shared

    private var colis: Colis? {
        store.colis.first { $0.id == colisId }
    }

    var body: some View {
        Group {
            if let colis {
                contenu(colis)
            } else {
                ContentUnavailableView("Colis introuvable", systemImage: "shippingbox")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func contenu(_ c: Colis) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                // Mini-carte interactive en tête
                if let coord = c.coordonneeActuelle {
                    let route = c.itineraire
                    Map(position: $positionCarte, interactionModes: [.pan, .zoom]) {
                        if route.count >= 2 {
                            MapPolyline(coordinates: route)
                                .stroke(c.statut.couleur, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round, dash: [8, 6]))
                        }
                        ForEach(Array(route.enumerated()), id: \.offset) { idx, pt in
                            if idx < route.count - 1 {
                                Annotation("", coordinate: pt) {
                                    Circle()
                                        .fill(KargoPalette.cobalt.opacity(0.85))
                                        .frame(width: 10, height: 10)
                                        .overlay(Circle().stroke(.white, lineWidth: 2))
                                }
                            }
                        }
                        Annotation(c.lieuActuel.isEmpty ? c.nom : c.lieuActuel, coordinate: coord) {
                            ZStack {
                                Circle()
                                    .fill(c.statut.couleur.opacity(0.25))
                                    .frame(width: 44, height: 44)
                                Circle()
                                    .fill(c.statut.couleur)
                                    .frame(width: 30, height: 30)
                                    .overlay(Circle().stroke(.white, lineWidth: 2.5))
                                Image(systemName: c.transporteur.symbole)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                    .frame(height: 220)
                    .clipShape(.rect(cornerRadius: 24, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        if !c.lieuActuel.isEmpty {
                            Label(c.lieuActuel, systemImage: "mappin.and.ellipse")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .glassEffect(.regular, in: .capsule)
                                .padding(12)
                        }
                    }
                    .task(id: c.etapes.count) {
                        ajusterCamera(route: route, current: coord)
                    }
                }

                // Carte principale statut & progression
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(c.nom)
                                .font(.title2.weight(.semibold))
                            Text("\(c.transporteur.nom) · \(c.marchand)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        StatutBadge(statut: c.statut)
                    }

                    BarreEtapes(statut: c.statut, progression: c.progression)

                    HStack {
                        if let eta = c.etaTexte, !eta.isEmpty {
                            Label(eta, systemImage: "clock.fill")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(c.statut.couleur)
                        } else {
                            Label("Mise à jour : \(c.derniereMaj.formatted(.relative(presentation: .named)))", systemImage: "arrow.clockwise")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(Int(c.progression * 100)) %")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(18)
                .kargoGlassCard(cornerRadius: 24)

                // Actions rapides
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            Task {
                                let msg = await liveManager.basculer(c)
                                store.afficherBandeau(msg)
                            }
                        } label: {
                            let epingle = liveManager.estEpingle(c)
                            Label(epingle ? "Désépingler" : "Live Activity", systemImage: epingle ? "pin.slash.fill" : "pin.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(liveManager.estEpingle(c) ? KargoPalette.carmin : KargoPalette.cobalt)

                        if c.urlOfficielle != nil {
                            Button {
                                afficherSafari = true
                            } label: {
                                Label("Transporteur", systemImage: "safari.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                // Numéro de suivi & info
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Numéro de suivi")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Text(c.numeroSuivi)
                                .font(.body.monospaced().weight(.semibold))
                                .textSelection(.enabled)
                        }
                        Spacer()
                        Button {
                            UIPasteboard.general.string = c.numeroSuivi
                            copieOk = true
                            store.afficherBandeau("Numéro copié !")
                            Task {
                                try? await Task.sleep(for: .seconds(1.5))
                                copieOk = false
                            }
                        } label: {
                            Image(systemName: copieOk ? "checkmark" : "doc.on.doc")
                                .font(.body.weight(.semibold))
                                .frame(width: 36, height: 36)
                        }
                        .kargoGlassCapsule(interactive: true)
                    }

                    if let note = c.noteServeur, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .kargoGlassCard(cornerRadius: 20)

                // Timeline complète
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Historique")
                            .font(.headline)
                        Spacer()
                        Text("\(c.etapes.count) étape(s)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(Array(c.etapes.sorted(by: { $0.date > $1.date }).enumerated()), id: \.element.id) { idx, ev in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(idx == 0 ? ev.statut.couleur : Color.secondary.opacity(0.4))
                                    .frame(width: idx == 0 ? 12 : 9, height: idx == 0 ? 12 : 9)
                                    .padding(.top, 4)
                                if idx < c.etapes.count - 1 {
                                    Rectangle()
                                        .fill(Color.primary.opacity(0.10))
                                        .frame(width: 2)
                                        .frame(minHeight: 34)
                                }
                            }
                            .frame(width: 14)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(ev.titre)
                                        .font(.subheadline.weight(idx == 0 ? .semibold : .medium))
                                        .foregroundStyle(idx == 0 ? .primary : .secondary)
                                    Spacer()
                                    Text(ev.date.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                }
                                if !ev.detail.isEmpty && ev.detail != ev.titre {
                                    Text(ev.detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if !ev.lieu.isEmpty {
                                    Label(ev.lieu, systemImage: "mappin")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(idx == 0 ? ev.statut.couleur : .secondary)
                                }
                            }
                        }
                    }
                }
                .padding(18)
                .kargoGlassCard(cornerRadius: 24)
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 30)
        }
        .background(KargoGlassBackground())
        .navigationTitle(c.transporteur.nom)
        .refreshable {
            await store.rafraichir(colisId: c.id)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        nouveauNom = c.nom
                        afficherRenommer = true
                    } label: {
                        Label("Renommer", systemImage: "pencil")
                    }
                    Button {
                        Task { await store.rafraichir(colisId: c.id) }
                    } label: {
                        Label("Actualiser", systemImage: "arrow.clockwise")
                    }
                    Button {
                        store.archiver(c.id, archive: !c.archive)
                    } label: {
                        Label(c.archive ? "Restaurer" : "Archiver", systemImage: c.archive ? "arrow.uturn.backward" : "archivebox")
                    }
                    Divider()
                    Button(role: .destructive) {
                        store.supprimer(c.id)
                        dismiss()
                    } label: {
                        Label("Supprimer", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $afficherSafari) {
            if let url = c.urlOfficielle {
                SafariView(url: url).ignoresSafeArea()
            }
        }
        .alert("Renommer le colis", isPresented: $afficherRenommer) {
            TextField("Nom personnalisé", text: $nouveauNom)
            Button("Annuler", role: .cancel) {}
            Button("Enregistrer") {
                store.renommer(c.id, nouveauNom: nouveauNom)
            }
        }
    }

    private func ajusterCamera(route: [CLLocationCoordinate2D], current: CLLocationCoordinate2D) {
        if route.count >= 2 {
            let lats = route.map(\.latitude)
            let lons = route.map(\.longitude)
            guard let minLat = lats.min(), let maxLat = lats.max(),
                  let minLon = lons.min(), let maxLon = lons.max() else { return }
            let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
            let span = MKCoordinateSpan(
                latitudeDelta: max((maxLat - minLat) * 1.45, 0.25),
                longitudeDelta: max((maxLon - minLon) * 1.45, 0.25)
            )
            positionCarte = .region(MKCoordinateRegion(center: center, span: span))
        } else {
            positionCarte = .region(MKCoordinateRegion(
                center: current,
                span: MKCoordinateSpan(latitudeDelta: 0.4, longitudeDelta: 0.4)
            ))
        }
    }
}
