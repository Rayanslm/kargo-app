import SwiftUI
import WatchConnectivity

@MainActor
final class KargoWatchSession: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var payload: KargoWatchPayload?

    override init() {
        if let data = UserDefaults.standard.data(forKey: KargoWatchPayload.storageKey) {
            payload = try? JSONDecoder().decode(KargoWatchPayload.self, from: data)
        }
        super.init()
        guard WCSession.isSupported else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo["payload"] as? Data,
              let next = try? JSONDecoder().decode(KargoWatchPayload.self, from: data) else { return }
        DispatchQueue.main.async {
            UserDefaults.standard.set(data, forKey: KargoWatchPayload.storageKey)
            self.payload = next
        }
    }
}

struct KargoWatchHomeView: View {
    @StateObject private var session = KargoWatchSession()

    var body: some View {
        NavigationStack {
            Group {
                if let payload = session.payload, !payload.parcels.isEmpty {
                    List {
                        Section {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(payload.activeCount) colis actifs")
                                        .font(.headline)
                                    Text("\(payload.deliveredCount) livrés au total")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "shippingbox.fill")
                                    .font(.title2)
                                    .foregroundStyle(.blue)
                            }
                        }
                        Section("Mes colis") {
                            ForEach(payload.parcels) { parcel in
                                NavigationLink {
                                    KargoWatchParcelView(parcel: parcel, updatedAt: payload.updatedAt)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(parcel.name).font(.headline).lineLimit(1)
                                            Spacer(minLength: 3)
                                            Circle().fill(color(for: parcel.status)).frame(width: 7, height: 7)
                                        }
                                        Text(parcel.statusLabel)
                                            .font(.caption)
                                            .foregroundStyle(color(for: parcel.status))
                                        ProgressView(value: parcel.progress)
                                            .tint(color(for: parcel.status))
                                    }
                                    .padding(.vertical, 3)
                                }
                            }
                        }
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "shippingbox")
                            .font(.largeTitle)
                            .foregroundStyle(.blue)
                        Text("Aucun colis synchronisé")
                            .font(.headline)
                        Text("Ouvre Kargo sur ton iPhone pour envoyer tes suivis à l’Apple Watch.")
                            .font(.caption)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                }
            }
            .navigationTitle("Kargo")
        }
    }

    private func color(for status: String) -> Color {
        switch status {
        case "out_for_delivery", "delivered": return .green
        case "ready_for_pickup": return .blue
        case "exception": return .red
        case "ordered", "shipped": return .orange
        default: return .cyan
        }
    }
}

private struct KargoWatchParcelView: View {
    let parcel: KargoWatchParcel
    let updatedAt: Date

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "shippingbox.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.blue)
                Text(parcel.name).font(.headline)
                Text(parcel.carrier).font(.caption).foregroundStyle(.secondary)
                Text(parcel.statusLabel).font(.title3.weight(.semibold))
                    .foregroundStyle(color)
                ProgressView(value: parcel.progress).tint(color)
                if !parcel.location.isEmpty {
                    Label(parcel.location, systemImage: "mappin.and.ellipse")
                        .font(.caption)
                }
                if !parcel.eta.isEmpty {
                    Label(parcel.eta, systemImage: "clock")
                        .font(.caption)
                }
                Text("Mis à jour \(updatedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
        .navigationTitle("Suivi")
    }

    private var color: Color {
        switch parcel.status {
        case "out_for_delivery", "delivered": return .green
        case "ready_for_pickup": return .blue
        case "exception": return .red
        default: return .cyan
        }
    }
}
