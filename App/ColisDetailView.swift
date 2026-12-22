import SwiftUI
import MapKit
import UIKit
import EventKit

struct ColisDetailView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let colisId: UUID

    @State private var afficherSafari = false
    @State private var afficherEdition = false
    @State private var positionCarte: MapCameraPosition = .automatic
    @State private var copieOk = false
    @State private var copiePinOk = false
    @State private var ajoutCalendrierEnCours = false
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

    private func textePartage(_ c: Colis) -> String {
        var lignes: [String] = [
            "📦 \(c.nom)",
            "Transporteur : \(c.transporteur.nom)",
            "N° de suivi : \(c.numeroSuivi)",
            "Statut : \(c.statut.libelle) (\(Int(c.progression * 100)) %)",
        ]
        if let eta = c.etaTexte, !eta.isEmpty {
            lignes.append("Livraison estimée : \(eta)")
        }
        if !c.lieuActuel.isEmpty {
            lignes.append("Position : \(c.lieuActuel)")
        }
        if let url = c.urlOfficielle {
            lignes.append("Suivi : \(url.absoluteString)")
        }
        return lignes.joined(separator: "\n")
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
                                        .fill(Color.accentColor.opacity(0.85))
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

                // Carte dédiée Code de retrait / Point relais
                if c.aUnCodeRetrait || !(c.noteRelais?.isEmpty ?? true) || c.dateLimiteRetrait != nil {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Retrait & point relais", systemImage: "lock.open.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Spacer()
                            if let deadline = c.dateLimiteRetrait {
                                Label(
                                    "Avant le \(deadline.formatted(.dateTime.day().month(.abbreviated)))",
                                    systemImage: c.rappelRetraitActif ? "bell.badge.fill" : "calendar"
                                )
                                .font(.caption.weight(.medium))
                                .foregroundStyle(KargoPalette.ambre)
                            }
                        }

                        if let pin = c.codeRetrait, !pin.isEmpty {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Code de retrait / PIN")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(pin)
                                        .font(.title3.monospaced().weight(.semibold))
                                        .textSelection(.enabled)
                                }
                                Spacer()
                                Button {
                                    UIPasteboard.general.string = pin
                                    copiePinOk = true
                                    store.afficherBandeau("Code de retrait copié !")
                                    Task {
                                        try? await Task.sleep(for: .seconds(1.5))
                                        copiePinOk = false
                                    }
                                } label: {
                                    Label(copiePinOk ? "Copié" : "Copier", systemImage: copiePinOk ? "checkmark" : "doc.on.doc")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }

                        if let relais = c.noteRelais, !relais.isEmpty {
                            Text(relais)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(16)
                    .kargoGlassCard(cornerRadius: 22)
                }

                // Actions rapides
                GlassEffectContainer(spacing: 10) {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            if c.estActif {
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
                                .tint(liveManager.estEpingle(c) ? KargoPalette.carmin : nil)
                            }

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

                        HStack(spacing: 10) {
                            ShareLink(item: textePartage(c)) {
                                Label("Partager", systemImage: "square.and.arrow.up")
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)

                            if let etaDate = c.dateLivraisonPourCalendrier {
                                Button {
                                    Task { await ajouterAuCalendrier(c, date: etaDate) }
                                } label: {
                                    Label("Calendrier", systemImage: "calendar.badge.plus")
                                        .font(.subheadline.weight(.medium))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                }
                                .buttonStyle(.bordered)
                                .disabled(ajoutCalendrierEnCours)
                            }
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

                    let ordonnees = c.etapes.sorted(by: { $0.date > $1.date })
                    ForEach(Array(ordonnees.enumerated()), id: \.element.id) { idx, ev in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(idx == 0 ? ev.statut.couleur : Color.secondary.opacity(0.4))
                                    .frame(width: idx == 0 ? 12 : 9, height: idx == 0 ? 12 : 9)
                                    .padding(.top, 4)
                                if idx < ordonnees.count - 1 {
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
            await store.rafraichir(colisId: c.id, force: true)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    afficherEdition = true
                } label: {
                    Image(systemName: "pencil")
                }
                .accessibilityLabel("Modifier")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        afficherEdition = true
                    } label: {
                        Label("Modifier / Code de retrait", systemImage: "pencil")
                    }
                    if c.statut != .delivered {
                        Button {
                            store.marquerCommeLivre(c.id)
                        } label: {
                            Label("Marquer comme livré", systemImage: "checkmark.seal")
                        }
                    }
                    Button {
                        Task {
                            let ok = await store.rafraichir(colisId: c.id, force: true)
                            store.afficherBandeau(ok ? "Colis actualisé." : "Serveur injoignable.")
                        }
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
        .sheet(isPresented: $afficherEdition) {
            ColisEditSheet(colis: c)
        }
    }

    private func ajouterAuCalendrier(_ c: Colis, date: Date) async {
        ajoutCalendrierEnCours = true
        defer { ajoutCalendrierEnCours = false }

        let eventStore = EKEventStore()
        do {
            let granted = try await eventStore.requestWriteOnlyAccessToEvents()
            guard granted else {
                store.afficherBandeau("Autorise le Calendrier dans Réglages iOS › Kargo.")
                return
            }
            let event = EKEvent(eventStore: eventStore)
            event.title = "Livraison · \(c.nom)"
            event.startDate = date
            event.endDate = Calendar.current.date(byAdding: .hour, value: 1, to: date) ?? date.addingTimeInterval(3600)
            event.notes = "\(c.transporteur.nom) — N° \(c.numeroSuivi)\n\(c.etaTexte ?? "")"
            event.calendar = eventStore.defaultCalendarForNewEvents
            try eventStore.save(event, span: .thisEvent)
            store.afficherBandeau("Événement ajouté au Calendrier Apple !")
        } catch {
            store.afficherBandeau("Impossible d'ajouter au calendrier : \(error.localizedDescription)")
        }
    }

    private func ajusterCamera(route: [CLLocationCoordinate2D], current: CLLocationCoordinate2D) {
        if route.count >= 2 {
            let lats = route.map(\.latitude)
            let lons = route.map(\.longitude)
            guard let minLat = lats.min(), let maxLat = lats.max(),
                  let minLon = lons.min(), let maxLon = lons.max() else { return }
            let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
            let latDelta = min(max((maxLat - minLat) * 1.45, 0.25), 140)
            let lonDelta = min(max((maxLon - minLon) * 1.45, 0.25), 300)
            positionCarte = .region(MKCoordinateRegion(
                center: center,
                span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
            ))
        } else {
            positionCarte = .region(MKCoordinateRegion(
                center: current,
                span: MKCoordinateSpan(latitudeDelta: 0.4, longitudeDelta: 0.4)
            ))
        }
    }
}
