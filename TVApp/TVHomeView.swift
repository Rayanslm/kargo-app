import SwiftUI

struct TVHomeView: View {
    @ObservedObject var store: TVStore
    @Binding var selectedParcelId: UUID?
    @Environment(\.scenePhase) private var scenePhase

    @FocusState private var focusedCardId: UUID?
    @State private var lastVisitedParcelId: UUID? = nil
    @State private var lastKnownOrder: [UUID] = []

    private let columns = [
        GridItem(.flexible(), spacing: 48),
        GridItem(.flexible(), spacing: 48),
        GridItem(.flexible(), spacing: 48)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                TVBackdrop()

                if store.isLoading && store.activeParcels.isEmpty {
                    VStack(spacing: 24) {
                        ProgressView()
                            .scaleEffect(1.5)
                        Text("Synchronisation des colis…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                } else if store.activeParcels.isEmpty {
                    emptyStateView
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 36) {
                            headerBar

                            if store.isOffline {
                                offlineBanner
                            }

                            LazyVGrid(columns: columns, alignment: .leading, spacing: 48) {
                                ForEach(store.activeParcels) { parcel in
                                    Button {
                                        lastVisitedParcelId = parcel.id
                                        lastKnownOrder = store.activeParcels.map(\.id)
                                        selectedParcelId = parcel.id
                                    } label: {
                                        TVParcelCardView(colis: parcel)
                                    }
                                    .buttonStyle(.card)
                                    .focused($focusedCardId, equals: parcel.id)
                                }
                            }
                        }
                        .padding(.horizontal, 80)
                        .padding(.vertical, 60)
                    }
                }
            }
            .navigationDestination(item: $selectedParcelId) { parcelId in
                TVParcelDetailView(store: store, parcelId: parcelId)
            }
            .onAppear {
                restoreFocusIfNeeded()
            }
            .onChange(of: selectedParcelId) { _, newValue in
                if newValue == nil {
                    restoreFocusIfNeeded()
                }
            }
            .task(id: scenePhase) {
                // Rafraîchissement automatique toutes les 3 min sur l'accueil, uniquement quand l'app est active
                guard scenePhase == .active, !store.isDemoMode else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 180_000_000_000)
                    guard !Task.isCancelled else { break }
                    await store.syncFromServer()
                }
            }
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 16) {
                    Text("En cours")
                        .font(.title3)
                        .fontWeight(.semibold)
                    if store.isDemoMode {
                        Text("Données d'exemple")
                            .font(.caption)
                            .foregroundStyle(TVPalette.ambre)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(TVPalette.ambre.opacity(0.16), in: Capsule())
                    }
                }
                Text("Mis à jour à \(TVStore.formattedHour(store.lastSyncDate))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                Task { await store.manualRefreshAll() }
            } label: {
                Label("Actualiser", systemImage: "arrow.clockwise")
                    .font(.callout)
            }
            .buttonStyle(.bordered)
        }
    }

    private var offlineBanner: some View {
        HStack(spacing: 24) {
            Image(systemName: "wifi.slash")
                .font(.headline)
                .foregroundStyle(TVPalette.ambre)

            Text("Serveur hors ligne · Dernière synchro à \(TVStore.formattedHour(store.lastSyncDate))")
                .font(.callout)
                .foregroundStyle(.primary)

            Spacer()

            Button("Réessayer") {
                Task { await store.syncFromServer() }
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
        .background(TVPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var emptyStateView: some View {
        VStack(spacing: 32) {
            ContentUnavailableView {
                Label("Aucun colis en cours", systemImage: "shippingbox")
            } description: {
                Text("Ajoute un colis dans Kargo sur ton iPhone pour le suivre ici.")
            }
            .frame(maxWidth: 900)

            HStack(spacing: 28) {
                Button {
                    Task { await store.manualRefreshAll() }
                } label: {
                    Label("Actualiser", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 80)
        .padding(.vertical, 60)
    }

    private func restoreFocusIfNeeded() {
        let currentIds = store.activeParcels.map(\.id)
        guard !currentIds.isEmpty else { return }

        if let visited = lastVisitedParcelId {
            if currentIds.contains(visited) {
                focusedCardId = visited
                return
            }
            // Si le colis quitté n'est plus là, focus sur son voisin
            if let oldIdx = lastKnownOrder.firstIndex(of: visited) {
                let clamped = min(oldIdx, currentIds.count - 1)
                focusedCardId = currentIds[clamped]
                return
            }
        }
        // Focus initial sur la première carte
        if focusedCardId == nil || !currentIds.contains(focusedCardId!) {
            focusedCardId = currentIds.first
        }
    }
}
