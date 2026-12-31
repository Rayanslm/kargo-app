import Foundation

/// Modèle minimal et non sensible envoyé à l'Apple Watch.
struct KargoWatchParcel: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let carrier: String
    let status: String
    let statusLabel: String
    let progress: Double
    let location: String
    let eta: String
    var pickupCode: String? = nil
    var pickupMode: String? = nil
    var carrierId: String? = nil
    var carrierName: String? = nil
    var pickupDeadline: String? = nil
    var updatedAt: Date? = nil
    /// Coordonnées du point relais (destination), absentes des anciens envois.
    var relayLatitude: Double? = nil
    var relayLongitude: Double? = nil
}

struct KargoWatchPayload: Codable {
    static let storageKey = "kargo_watch_payload_v1"

    let updatedAt: Date
    let activeCount: Int
    let deliveredCount: Int
    let parcels: [KargoWatchParcel]
}
