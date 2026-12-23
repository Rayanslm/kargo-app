import SwiftUI
import MapKit

struct TVParcelDetailView: View {
    @ObservedObject var store: TVStore
    let parcelId: UUID
    @Environment(\.scenePhase) private var scenePhase

    @State private var codeRevealed: Bool = false
    @State private var secondsRemaining: Int = 0
    @State private var revealTask: Task<Void, Never>? = nil

    private var colis: Colis? {
        store.colis.first(where: { $0.id == parcelId })
    }

    var body: some View {
        ZStack {
            TVBackdrop()

            if let colis {
                GeometryReader { geo in
                    let totalWidth = max(1000, geo.size.width - 160)
                    let leftWidth = (totalWidth - 48) * 0.60
                    let rightWidth = (totalWidth - 48) * 0.40

                    HStack(alignment: .top, spacing: 48) {
                        leftColumn(colis)
                            .frame(width: leftWidth, alignment: .topLeading)

                        rightColumn(colis)
                            .frame(width: rightWidth, alignment: .topLeading)
                    }
                    .padding(.horizontal, 80)
                    .padding(.vertical, 60)
                }
            } else {
                ContentUnavailableView(
                    "Colis introuvable",
                    systemImage: "shippingbox",
                    description: Text("Ce colis n'est plus dans la liste.")
                )
            }
        }
        .onDisappear {
            revealTask?.cancel()
            codeRevealed = false
            secondsRemaining = 0
        }
        .task(id: scenePhase) {
            // Rafraîchissement automatique /sync/parcels toutes les 60 s tant que la fiche est ouverte et active
            guard scenePhase == .active, !store.isDemoMode else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard !Task.isCancelled else { break }
                await store.syncFromServer()
            }
        }
    }

    // MARK: - Colonne gauche (60 %) : nom, statut, date prévue, alerte éventuelle, étapes navigables au focus

    private func leftColumn(_ colis: Colis) -> some View {
        let blocage = TVBlocageColis.detecter(pour: colis)
        let etapes = colis.etapes.sorted { $0.date > $1.date }

        return ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                // En-tête colis
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        Text(colis.transporteur.nom)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Text("·")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Text(colis.numeroSuivi)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            Task { await store.manualRefreshSingle(id: colis.id) }
                        } label: {
                            Label("Actualiser", systemImage: "arrow.clockwise")
                                .font(.callout)
                        }
                        .buttonStyle(.bordered)
                    }

                    Text(colis.nom)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .lineLimit(2)

                    HStack(spacing: 20) {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(TVPalette.couleurStatut(colis.statut))
                                .frame(width: 14, height: 14)
                            Text(colis.statut.libelle)
                                .font(.headline)
                        }
                        if let eta = colis.etaTexte, !eta.isEmpty {
                            Text("· \(eta)")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text("Mis à jour à \(TVStore.formattedHour(store.lastSyncDate ?? colis.derniereMaj))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Bandeau d'alerte éventuel (sans bouton web)
                if let blocage {
                    HStack(alignment: .top, spacing: 18) {
                        Image(systemName: blocage.icone)
                            .font(.title3)
                            .foregroundStyle(TVPalette.ambre)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(blocage.titreDetail)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(blocage.texteDetail)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(TVPalette.ambre.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(TVPalette.ambre.opacity(0.35), lineWidth: 1)
                    )
                }

                // Historique des étapes navigable au focus
                VStack(alignment: .leading, spacing: 16) {
                    Text("Étapes du suivi")
                        .font(.headline)

                    if etapes.isEmpty {
                        Text("Aucune étape transmise par le transporteur pour l'instant.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(etapes) { etape in
                            Button { } label: {
                                HStack(alignment: .top, spacing: 18) {
                                    Image(systemName: etape.statut.symbole)
                                        .font(.callout)
                                        .foregroundStyle(TVPalette.couleurStatut(etape.statut))
                                        .frame(width: 30)

                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(etape.titre)
                                            .font(.callout)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(.primary)
                                        if !etape.detail.isEmpty {
                                            Text(etape.detail)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }
                                        HStack(spacing: 12) {
                                            if !etape.lieu.isEmpty {
                                                Text(etape.lieu)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Text(Self.formatStepDate(etape.date))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(20)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(TVPalette.surfaceElevated)
                            }
                            .buttonStyle(.card)
                        }
                    }
                }
            }
            .padding(.bottom, 40)
        }
    }

    // MARK: - Colonne droite (40 %) : carte non interactive, prédiction 2 lignes, code de retrait masqué

    private func rightColumn(_ colis: Colis) -> some View {
        let coord = parcelCoordinate(colis)

        return VStack(alignment: .leading, spacing: 28) {
            if let coord {
                Map(initialPosition: .region(MKCoordinateRegion(
                    center: coord,
                    span: MKCoordinateSpan(latitudeDelta: 0.18, longitudeDelta: 0.18)
                ))) {
                    Marker(colis.lieuActuel, coordinate: coord)
                        .tint(TVPalette.couleurStatut(colis.statut))
                }
                .allowsHitTesting(false)
                .frame(height: 340)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityLabel("Position actuelle : \(colis.lieuActuel)")
            }

            // Prédiction / estimation sur 2 lignes
            VStack(alignment: .leading, spacing: 8) {
                Text("Livraison estimée")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(colis.etaTexte ?? "Date en cours d'estimation")
                    .font(.headline)
                    .lineLimit(1)
                Text(colis.lieuActuel.isEmpty ? "Position en attente" : colis.lieuActuel)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TVPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            // Code de retrait masqué par défaut (20 secondes sur action explicite)
            if let code = colis.codeRetrait, !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Code de retrait")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let relais = colis.noteRelais, !relais.isEmpty {
                        Text(relais)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    Text(codeRevealed ? code : "••••••")
                        .font(.title3)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .accessibilityLabel(codeRevealed ? "Code de retrait : \(code)" : "Code de retrait masqué")

                    if codeRevealed {
                        Text("Masqué automatiquement dans \(secondsRemaining) s")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Afficher le code") {
                            revealCodeFor20Seconds()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TVPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }

            Spacer(minLength: 0)
        }
    }

    private func revealCodeFor20Seconds() {
        revealTask?.cancel()
        codeRevealed = true
        secondsRemaining = 20
        revealTask = Task {
            for remaining in stride(from: 19, through: 0, by: -1) {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                secondsRemaining = remaining
            }
            codeRevealed = false
        }
    }

    private func parcelCoordinate(_ colis: Colis) -> CLLocationCoordinate2D? {
        if let lat = colis.latitude, let lon = colis.longitude {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        if let step = colis.etapes.sorted(by: { $0.date > $1.date }).first, let c = step.coordonnee {
            return c
        }
        return nil
    }

    private static func formatStepDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "fr_FR")
        df.dateFormat = "d MMM · HH:mm"
        return df.string(from: date)
    }
}
