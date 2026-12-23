import SwiftUI

struct TVDeliveredView: View {
    @ObservedObject var store: TVStore
    @State private var selectedParcelId: UUID? = nil

    private let columns = [
        GridItem(.flexible(), spacing: 48),
        GridItem(.flexible(), spacing: 48),
        GridItem(.flexible(), spacing: 48)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                TVBackdrop()

                if store.deliveredParcels.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun colis livré", systemImage: "checkmark.seal")
                    } description: {
                        Text("Les colis livrés récemment apparaîtront ici.")
                    }
                    .padding(.horizontal, 80)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 36) {
                            HStack {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Livrés")
                                        .font(.title3)
                                        .fontWeight(.semibold)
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

                            LazyVGrid(columns: columns, alignment: .leading, spacing: 48) {
                                ForEach(store.deliveredParcels) { parcel in
                                    Button {
                                        selectedParcelId = parcel.id
                                    } label: {
                                        TVParcelCardView(colis: parcel)
                                    }
                                    .buttonStyle(.card)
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
        }
    }
}
