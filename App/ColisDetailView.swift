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
        if let pin = c.codeRetrait, !pin.isEmpty {
            lignes.append("Code de retrait : \(pin)")
        }
        if let relais = c.noteRelais, !relais.isEmpty {
            lignes.append("Point relais : \(relais)")
        }
        if let eta = c.etaTexte, !eta.isEmpty {
            lignes.append("Livraison estimée : \(eta)")
        }
        if !c.lieuExactAffiche.isEmpty {
            lignes.append("Position : \(c.lieuExactAffiche)")
        }
        if let url = c.urlOfficielle {
            lignes.append("Suivi : \(url.absoluteString)")
        }
        return lignes.joined(separator: "\n")
    }

    private func ouvrirDansPlans(_ c: Colis) {
        guard let coord = c.coordonneeActuelle else { return }
        KargoHaptics.impact(.light)
        let placemark = MKPlacemark(coordinate: coord)
        let item = MKMapItem(placemark: placemark)
        item.name = c.lieuExactAffiche
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }

    private func compteAReboursRetrait(_ deadline: Date) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: deadline)).day ?? 0
        if days < 0 { return "Délai dépassé" }
        if days == 0 { return "Dernier jour !" }
        if days == 1 { return "Demain" }
        return "Dans \(days) jours"
    }

    @ViewBuilder
    private func contenu(_ c: Colis) -> some View {
        let estRelaisBanner = c.aUnCodeRetrait || !(c.noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) || c.dateLimiteRetrait != nil || (c.statut == .outForDelivery && c.estEnPointRelais)

        ScrollView {
            VStack(spacing: 16) {
                // Bannière Point Relais / Code de retrait en priorité tout en haut
                if estRelaisBanner {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Point relais & retrait", systemImage: "lock.open.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Spacer()
                            if let deadline = c.dateLimiteRetrait {
                                Label(
                                    compteAReboursRetrait(deadline),
                                    systemImage: c.rappelRetraitActif ? "bell.badge.fill" : "calendar"
                                )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(KargoPalette.ambre)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(KargoPalette.ambre.opacity(0.14), in: .capsule)
                            }
                        }

                        if let pin = c.codeRetrait, !pin.isEmpty {
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("CODE DE RETRAIT")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Text(pin)
                                        .font(.system(size: 32, weight: .bold, design: .monospaced))
                                        .textSelection(.enabled)
                                        .foregroundStyle(.primary)
                                }
                                Spacer()
                                Button {
                                    UIPasteboard.general.string = pin
                                    copiePinOk = true
                                    KargoHaptics.success()
                                    store.afficherBandeau("Code de retrait copié !")
                                    Task {
                                        try? await Task.sleep(for: .seconds(1.5))
                                        copiePinOk = false
                                    }
                                } label: {
                                    Label(copiePinOk ? "Copié" : "Copier", systemImage: copiePinOk ? "checkmark" : "doc.on.doc")
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 4)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }

                        if let relais = c.noteRelais, !relais.isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "mappin.and.ellipse")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(relais)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    if let deadline = c.dateLimiteRetrait {
                                        Text("À retirer avant le \(deadline.formatted(.dateTime.weekday(.wide).day().month(.wide)))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                        }

                        if c.coordonneeActuelle != nil {
                            HStack(spacing: 10) {
                                Button {
                                    ouvrirDansPlans(c)
                                } label: {
                                    Label("Ouvrir dans Plans", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                }
                                .buttonStyle(.bordered)
                                Button {
                                    if let coord = c.coordonneeActuelle {
                                        KargoHaptics.impact(.light)
                                        withAnimation(.snappy) {
                                            positionCarte = .region(MKCoordinateRegion(
                                                center: coord,
                                                span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                                            ))
                                        }
                                    }
                                } label: {
                                    Label("Centrer", systemImage: "scope")
                                        .font(.subheadline.weight(.medium))
                                        .padding(.vertical, 8)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    .padding(18)
                    .kargoGlassCard(cornerRadius: 24)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(Color.accentColor.opacity(0.35), lineWidth: 1.5)
                    )
                }

                // Mini-carte interactive haute précision
                if let coord = c.coordonneeActuelle {
                    let route = c.itineraire
                    let estRelaisPin = c.coordonneePointRelais != nil && (c.statut == .outForDelivery || c.aUnCodeRetrait)
                    Map(position: $positionCarte, interactionModes: [.pan, .zoom]) {
                        if route.count >= 2 {
                            MapPolyline(coordinates: route)
                                .stroke(c.statut.couleur, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round, dash: [8, 6]))
                        }
                        ForEach(Array(route.enumerated()), id: \.offset) { idx, pt in
                            if idx < route.count - 1 {
                                Annotation("", coordinate: pt) {
                                    Circle()
                                        .fill(Color.accentColor.opacity(0.9))
                                        .frame(width: 11, height: 11)
                                        .overlay(Circle().stroke(.white, lineWidth: 2))
                                }
                            }
                        }
                        Annotation("", coordinate: coord, anchor: .bottom) {
                            VStack(spacing: 3) {
                                Text(c.lieuExactAffiche)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .glassEffect(.regular, in: .capsule)
                                ZStack {
                                    Circle()
                                        .fill(c.statut.couleur.opacity(0.28))
                                        .frame(width: 48, height: 48)
                                    Circle()
                                        .fill(estRelaisPin ? Color.accentColor : c.statut.couleur)
                                        .frame(width: 32, height: 32)
                                        .overlay(Circle().stroke(.white, lineWidth: 2.5))
                                    Image(systemName: estRelaisPin ? "lock.open.fill" : c.transporteur.symbole)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                }
                            }
                        }
                    }
                    .frame(height: 250)
                    .clipShape(.rect(cornerRadius: 24, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        HStack(spacing: 6) {
                            Image(systemName: estRelaisPin ? "mappin.circle.fill" : "mappin.and.ellipse")
                                .foregroundStyle(c.statut.couleur)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(c.lieuExactAffiche)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                Text(c.dateDernierePosition.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .glassEffect(.regular, in: .capsule)
                        .padding(12)
                    }
                    .overlay(alignment: .topTrailing) {
                        VStack(spacing: 8) {
                            Button {
                                KargoHaptics.impact(.light)
                                let spanVal: Double = (c.coordonneePointRelais != nil || c.statut == .outForDelivery) ? 0.008 : 0.08
                                withAnimation(.snappy) {
                                    positionCarte = .region(MKCoordinateRegion(
                                        center: coord,
                                        span: MKCoordinateSpan(latitudeDelta: spanVal, longitudeDelta: spanVal)
                                    ))
                                }
                            } label: {
                                Image(systemName: "scope")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 36, height: 36)
                            }
                            .kargoGlassCapsule(interactive: true)
                            .accessibilityLabel("Centrer précisément")

                            Button {
                                ouvrirDansPlans(c)
                            } label: {
                                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 36, height: 36)
                            }
                            .kargoGlassCapsule(interactive: true)
                            .accessibilityLabel("Ouvrir dans Plans")
                        }
                        .padding(12)
                    }
                    .task(id: "\(c.etapes.count)-\(c.pickupLat ?? 0)-\(c.pickupLon ?? 0)") {
                        ajusterCamera(route: route, current: coord, exactRelay: c.coordonneePointRelais != nil)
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
                        if let countdown = c.compteAReboursETA {
                            Label(countdown, systemImage: "clock.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(c.statut.couleur)
                        } else if let duree = c.dureeDepuisExpedition {
                            Label(duree, systemImage: "calendar")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(Int(c.progression * 100)) %")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if let duree = c.dureeDepuisExpedition, c.compteAReboursETA != nil {
                        HStack(spacing: 6) {
                            Image(systemName: "shippingbox")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(duree)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("MàJ \(c.derniereMaj.formatted(.relative(presentation: .named)))")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .padding(18)
                .kargoGlassCard(cornerRadius: 24)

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
                                    KargoHaptics.impact(.light)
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
                            KargoHaptics.success()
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

                // Timeline enrichie avec icônes distinctes par étape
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
                                ZStack {
                                    Circle()
                                        .fill(idx == 0 ? ev.statut.couleur : ev.statut.couleur.opacity(0.16))
                                        .frame(width: 26, height: 26)
                                    Image(systemName: ev.statut.symbole)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(idx == 0 ? .white : ev.statut.couleur)
                                }
                                if idx < ordonnees.count - 1 {
                                    Rectangle()
                                        .fill(Color.primary.opacity(0.10))
                                        .frame(width: 2)
                                        .frame(minHeight: 34)
                                }
                            }
                            .frame(width: 26)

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
            KargoHaptics.impact(.light)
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
                    if c.coordonneeActuelle != nil {
                        Button {
                            ouvrirDansPlans(c)
                        } label: {
                            Label("Ouvrir dans Plans", systemImage: "map")
                        }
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
                            if ok { KargoHaptics.success() } else { KargoHaptics.error() }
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
            KargoHaptics.success()
            store.afficherBandeau("Événement ajouté au Calendrier Apple !")
        } catch {
            KargoHaptics.error()
            store.afficherBandeau("Impossible d'ajouter au calendrier : \(error.localizedDescription)")
        }
    }

    private func ajusterCamera(route: [CLLocationCoordinate2D], current: CLLocationCoordinate2D, exactRelay: Bool) {
        if route.count >= 2 && !exactRelay {
            let lats = route.map(\.latitude)
            let lons = route.map(\.longitude)
            guard let minLat = lats.min(), let maxLat = lats.max(),
                  let minLon = lons.min(), let maxLon = lons.max() else { return }
            let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
            let latDelta = min(max((maxLat - minLat) * 1.45, 0.2), 140)
            let lonDelta = min(max((maxLon - minLon) * 1.45, 0.2), 300)
            positionCarte = .region(MKCoordinateRegion(
                center: center,
                span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
            ))
        } else {
            let spanVal: Double = exactRelay ? 0.015 : 0.25
            positionCarte = .region(MKCoordinateRegion(
                center: current,
                span: MKCoordinateSpan(latitudeDelta: spanVal, longitudeDelta: spanVal)
            ))
        }
    }
}
