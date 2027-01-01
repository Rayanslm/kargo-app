import MapKit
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
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        // Reprend le dernier contexte reçu, même s'il n'a pas encore été traité.
        appliquer(session.receivedApplicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        appliquer(applicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        appliquer(userInfo)
    }

    nonisolated private func appliquer(_ contexte: [String: Any]) {
        guard let data = contexte["payload"] as? Data,
              let next = try? JSONDecoder().decode(KargoWatchPayload.self, from: data) else { return }
        Task { @MainActor [weak self] in
            UserDefaults.standard.set(data, forKey: KargoWatchPayload.storageKey)
            self?.payload = next
        }
    }
}

private enum KargoWatchPickupFormatter {
    static func statusShort(_ raw: String) -> String {
        let value = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        if value.contains("retirer") || value.contains("disponible") { return "À retirer" }
        return raw
    }

    static func short(_ raw: String, status: String? = nil) -> String? {
        let value = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        let statut = (status ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        let modeCourt: String
        if value.contains("locker") || value.contains("consigne") { modeCourt = "Locker" }
        else if value.contains("relais") || value.contains("pickup") { modeCourt = "Point relais" }
        else if value.contains("domicile") || value.contains("home") { modeCourt = "Domicile" }
        else { modeCourt = raw }
        if (statut.contains("retirer") || statut.contains("retire") || statut.contains("disponible"))
            && (modeCourt == "Locker" || modeCourt == "Point relais") { return nil }
        return modeCourt.isEmpty ? nil : modeCourt
    }
}

private enum KargoWatchPalette {
    static func accent(_ scheme: ColorScheme) -> Color {
        Color.blue
    }

    static func status(_ status: String, scheme: ColorScheme) -> Color {
        let value = status.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        if value.contains("exception") || value.contains("incident") { return .red }
        if value.contains("delivered") || value.contains("livre") || value.contains("retire") { return .green }
        return accent(scheme)
    }
}

struct KargoWatchHomeView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var session = KargoWatchSession()
    private var accent: Color { KargoWatchPalette.accent(colorScheme) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let payload = session.payload, !payload.parcels.isEmpty {
                        HStack(spacing: 8) {
                            KargoWatchMetric(value: payload.activeCount, title: "ACTIFS", color: accent)
                            KargoWatchMetric(value: payload.deliveredCount, title: "LIVRÉS", color: accent)
                        }

                        Text("MES COLIS")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .tracking(1.1)
                            .foregroundStyle(.secondary)
                            .padding(.top, 3)

                        ForEach(payload.parcels) { parcel in
                            NavigationLink {
                                KargoWatchParcelView(parcel: parcel, updatedAt: payload.updatedAt)
                            } label: {
                                KargoWatchParcelCard(parcel: parcel)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("watch-parcel-\(parcel.id)")
                        }

                        Text("Mis à jour \(payload.updatedAt.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 2)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "shippingbox.fill")
                                .font(.system(size: 34, weight: .light))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(accent, accent.opacity(0.68))
                            Text("Aucun colis synchronisé")
                                .font(.headline)
                                .multilineTextAlignment(.center)
                            Text("Ouvre Kargo sur ton iPhone pour envoyer tes suivis à l’Apple Watch.")
                                .font(.caption2)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 14)
            }
            .navigationTitle("Kargo")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct KargoWatchMetric: View {
    let value: Int
    let title: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value.formatted())
                .font(.system(size: 21, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
                .contentTransition(.numericText())
            Text(title)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.7)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(color.opacity(0.16), lineWidth: 0.7)
        }
    }
}

private struct KargoWatchCarrierBadge: View {
    let id: String?
    let name: String

    private var assetName: String? {
        let key = (id ?? "").lowercased().filter { $0.isLetter || $0.isNumber }
        switch key {
        case "colissimo": return "KargoCarrierColissimo"
        case "laposte", "pickup": return "KargoCarrierLaPoste"
        case "chronopost", "shop2shop": return "KargoCarrierChronopost"
        case "mondialrelay": return "KargoCarrierMondialRelay"
        case "relaiscolis": return "KargoCarrierRelaisColis"
        case "dpd": return "KargoCarrierDPD"
        case "gls": return "KargoCarrierGLS"
        case "ups": return "KargoCarrierUPS"
        case "fedex": return "KargoCarrierFedEx"
        case "dhl", "dhlexpress", "dhlpaket", "dhlecommerce": return "KargoCarrierDHL"
        case "inpost": return "KargoCarrierInPost"
        case "amazon", "swiship": return "KargoCarrierAmazon"
        case "vintedgo": return "KargoCarrierVintedGo"
        case "cainiao": return "KargoCarrierCainiao"
        case "colisprive": return "KargoCarrierColisPrive"
        case "postnl": return "KargoCarrierPostNL"
        case "bpost": return "KargoCarrierBPost"
        case "royalmail": return "KargoCarrierRoyalMail"
        case "usps": return "KargoCarrierUSPS"
        default: return nil
        }
    }

    var body: some View {
        Group {
            if let assetName {
                Image(assetName).resizable().scaledToFit()
            } else {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(3)
        .frame(width: 29, height: 25)
        .background(Color.white.opacity(0.96), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.white.opacity(0.70), lineWidth: 0.7)
        }
        .accessibilityLabel(name)
    }
}

private struct KargoWatchParcelCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let parcel: KargoWatchParcel

    private var color: Color { KargoWatchPalette.status(parcel.status, scheme: colorScheme) }
    private var progress: Double {
        guard parcel.progress.isFinite else { return 0 }
        return min(max(parcel.progress, 0), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 7) {
                KargoWatchCarrierBadge(id: parcel.carrierId, name: parcel.carrierName ?? parcel.carrier)
                    .frame(width: 29, height: 25)

                VStack(alignment: .leading, spacing: 2) {
                    Text(parcel.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.72)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .layoutPriority(1)

                Spacer(minLength: 2)
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
                    .padding(.top, 4)
            }

            HStack(spacing: 6) {
                Text(KargoWatchPickupFormatter.statusShort(parcel.statusLabel))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                Spacer(minLength: 2)
                if let mode = parcel.pickupMode,
                   let modeCourt = KargoWatchPickupFormatter.short(mode, status: parcel.statusLabel) {
                    Text(modeCourt)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                        .layoutPriority(1)
                }
            }

            if let code = parcel.pickupCode, !code.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "key.horizontal.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(color)
                    Text("PIN")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(code)
                        .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
            }

            ProgressView(value: progress)
                .tint(color)

            if !parcel.eta.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Label(parcel.eta, systemImage: "clock")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.62)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(color.opacity(0.075), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(color.opacity(0.17), lineWidth: 0.8)
        }
        .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    }
}

private struct KargoWatchParcelView: View {
    @Environment(\.colorScheme) private var colorScheme
    let parcel: KargoWatchParcel
    let updatedAt: Date

    private var color: Color { KargoWatchPalette.status(parcel.status, scheme: colorScheme) }
    private var progress: Double {
        guard parcel.progress.isFinite else { return 0 }
        return min(max(parcel.progress, 0), 1)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "shippingbox.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(color)
                        Text(parcel.carrierName ?? parcel.carrier)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .foregroundStyle(color)
                    }
                    Text(parcel.name)
                        .font(.title3.weight(.bold))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(parcel.statusLabel)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(color)
                        .lineLimit(2)
                    ProgressView(value: progress).tint(color)
                }
                .padding(12)
                .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                if let latitude = parcel.relayLatitude, let longitude = parcel.relayLongitude {
                    let relais = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                    VStack(alignment: .leading, spacing: 4) {
                        Map(initialPosition: .region(MKCoordinateRegion(
                            center: relais,
                            latitudinalMeters: 700,
                            longitudinalMeters: 700
                        )), interactionModes: []) {
                            Marker("Relais", systemImage: "shippingbox.fill", coordinate: relais)
                                .tint(color)
                        }
                        .frame(height: 100)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        Text("Point relais")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if let deadline = parcel.pickupDeadline, !deadline.isEmpty {
                    Label(deadline, systemImage: "calendar").font(.caption).foregroundStyle(.secondary)
                }
                if !parcel.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Label {
                        Text(parcel.location)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "mappin.and.ellipse").foregroundStyle(color)
                    }
                    .font(.caption)
                }

                if !parcel.eta.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Label {
                        Text(parcel.eta)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "clock").foregroundStyle(color)
                    }
                    .font(.caption)
                }

                Text("Mis à jour \(updatedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.vertical, 10)
        }
        .navigationTitle("Suivi")
        .navigationBarTitleDisplayMode(.inline)
    }
}
