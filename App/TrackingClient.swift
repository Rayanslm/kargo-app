import Foundation

struct ServerHealth: Decodable {
    let status: String
    let service: String?
    let version: String?
    let carriers: Int?
    let gmail_connected: Bool?
}

struct ServerEvent: Decodable {
    let date: String
    let title: String
    let description: String
    let location: String
    let status: String
    let lat: Double?
    let lon: Double?
}

struct ServerTrackResponse: Decodable {
    let tracking_number: String
    let carrier: String
    let carrier_name: String
    let status: String
    let progress: Double
    let eta: String?
    let current_location: String
    let latitude: Double?
    let longitude: Double?
    let events: [ServerEvent]
    let tracking_url: String?
    let source: String
    let live: Bool
    let note: String?
}

struct GmailStatusResponse: Decodable {
    let connected: Bool
    let email_masked: String?
    let last_sync: String?
    let found_count: Int
    let error: String?
}

struct GmailParcelDTO: Decodable {
    let tracking_number: String
    let carrier: String
    let carrier_name: String
    let merchant: String
    let title: String
    let email_subject: String
    let email_date: String
    let tracking_url: String?
}

struct GmailSyncResponse: Decodable {
    let scanned: Int
    let parcels: [GmailParcelDTO]
    let synced_at: String
}

enum TrackingClientError: LocalizedError {
    case badURL
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "Adresse du serveur invalide."
        case .serverError(let msg): return msg
        }
    }
}

actor TrackingClient {
    static let defaultServerURL = "http://100.82.95.81:8795"
    static let lanServerURL = "http://192.168.10.100:8795"
    static let serverURLKey = "kargo_server_url_v1"

    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 28
        self.session = URLSession(configuration: cfg)
    }

    private func makeURL(_ base: String, path: String) throws -> URL {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + path) else { throw TrackingClientError.badURL }
        return url
    }

    private func decodeError(_ data: Data, fallback: String) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = obj["error"] as? String, !err.isEmpty {
            return err
        }
        return fallback
    }

    static func parseDate(_ raw: String) -> Date {
        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso1.date(from: raw) { return d }
        let iso2 = ISO8601DateFormatter()
        if let d = iso2.date(from: raw) { return d }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let d = df.date(from: raw) { return d }
        return Date()
    }

    func health(baseURL: String) async throws -> ServerHealth {
        let url = try makeURL(baseURL, path: "/health")
        let (data, resp) = try await session.data(from: url)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw TrackingClientError.serverError("Serveur Kargo injoignable.")
        }
        return try JSONDecoder().decode(ServerHealth.self, from: data)
    }

    func track(baseURL: String, number: String, carrierId: String?) async throws -> ServerTrackResponse {
        let url = try makeURL(baseURL, path: "/track")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload: [String: String] = ["number": number]
        if let carrierId, !carrierId.isEmpty {
            payload["carrier"] = carrierId
        }
        req.httpBody = try JSONEncoder().encode(payload)

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw TrackingClientError.serverError(decodeError(data, fallback: "Impossible d'interroger le suivi."))
        }
        return try JSONDecoder().decode(ServerTrackResponse.self, from: data)
    }

    /// Fallback direct Cainiao quand le mini-PC est hors ligne.
    func trackCainiaoDirect(number: String) async -> [EtapeColis] {
        guard let url = URL(string: "https://global.cainiao.com/global/detail.json?mailNos=\(number)&lang=en-US") else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let modules = json["module"] as? [[String: Any]],
              let first = modules.first,
              let list = first["detailList"] as? [[String: Any]] else {
            return []
        }
        return list.prefix(20).compactMap { item in
            let desc = (item["desc"] as? String) ?? (item["standerdDesc"] as? String) ?? ""
            guard !desc.isEmpty else { return nil }
            let ms = (item["time"] as? Double) ?? 0
            let date = ms > 1_000_000_000 ? Date(timeIntervalSince1970: ms / 1000.0) : Date()
            let lower = desc.lowercased()
            let st: StatutColis
            if lower.contains("delivered") { st = .delivered }
            else if lower.contains("out for delivery") { st = .outForDelivery }
            else if lower.contains("exception") || lower.contains("failed") { st = .exception }
            else if lower.contains("shipped") || lower.contains("picked up") { st = .shipped }
            else { st = .inTransit }
            return EtapeColis(date: date, titre: String(desc.prefix(80)), detail: desc, lieu: (item["city"] as? String) ?? "", statut: st)
        }
    }

    func gmailStatus(baseURL: String) async throws -> GmailStatusResponse {
        let url = try makeURL(baseURL, path: "/gmail/status")
        let (data, resp) = try await session.data(from: url)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw TrackingClientError.serverError("Statut Gmail indisponible.")
        }
        return try JSONDecoder().decode(GmailStatusResponse.self, from: data)
    }

    func gmailConnect(baseURL: String, email: String, appPassword: String) async throws -> GmailStatusResponse {
        let url = try makeURL(baseURL, path: "/gmail/connect")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["email": email, "app_password": appPassword])
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw TrackingClientError.serverError(decodeError(data, fallback: "Connexion Gmail échouée."))
        }
        return try JSONDecoder().decode(GmailStatusResponse.self, from: data)
    }

    func gmailSync(baseURL: String, days: Int = 45) async throws -> GmailSyncResponse {
        let url = try makeURL(baseURL, path: "/gmail/sync")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 45
        req.httpBody = try JSONEncoder().encode(["days": days])
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw TrackingClientError.serverError(decodeError(data, fallback: "Synchronisation Gmail échouée."))
        }
        return try JSONDecoder().decode(GmailSyncResponse.self, from: data)
    }

    func gmailDisconnect(baseURL: String) async throws -> GmailStatusResponse {
        let url = try makeURL(baseURL, path: "/gmail/disconnect")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw TrackingClientError.serverError("Déconnexion Gmail échouée.")
        }
        return try JSONDecoder().decode(GmailStatusResponse.self, from: data)
    }
}
