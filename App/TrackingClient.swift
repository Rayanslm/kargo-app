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

struct ServerBatchResponse: Decodable {
    let results: [ServerTrackResponse]
}

struct GmailStatusResponse: Decodable {
    let connected: Bool
    let email_masked: String?
    let last_sync: String?
    let found_count: Int
    let error: String?
}

struct GmailParcelDTO: Decodable, Identifiable, Hashable {
    let tracking_number: String
    let carrier: String
    let carrier_name: String
    let merchant: String
    let title: String
    let email_subject: String
    let email_date: String
    let tracking_url: String?

    var id: String { tracking_number }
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
        cfg.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: cfg)
    }

    private func cleanBase(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func candidateBases(primary: String) -> [String] {
        let p = cleanBase(primary)
        var list: [String] = []
        if !p.isEmpty { list.append(p) }
        for alt in [Self.defaultServerURL, Self.lanServerURL] {
            let c = cleanBase(alt)
            if !list.contains(c) {
                list.append(c)
            }
        }
        return list
    }

    private func makeURL(_ base: String, path: String) throws -> URL {
        guard let url = URL(string: cleanBase(base) + path) else { throw TrackingClientError.badURL }
        return url
    }

    private func decodeError(_ data: Data, fallback: String) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = obj["error"] as? String, !err.isEmpty {
            return err
        }
        return fallback
    }

    private func executeWithFallback<T>(
        baseURL: String,
        operation: (String) async throws -> T
    ) async throws -> (value: T, usedBaseURL: String) {
        var lastError: Error = TrackingClientError.serverError("Serveur Kargo injoignable.")
        for candidate in candidateBases(primary: baseURL) {
            do {
                let value = try await operation(candidate)
                return (value, candidate)
            } catch let err as TrackingClientError {
                // Erreur applicative HTTP (ex: 400 identifiants Gmail invalides) -> inutile de basculer
                if case .serverError = err {
                    throw err
                }
                lastError = err
            } catch {
                lastError = error
            }
        }
        throw lastError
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

    static func classifyCainiaoText(_ desc: String) -> StatutColis {
        let lower = desc.lowercased()
        if lower.contains("undelivered") || lower.contains("not delivered")
            || lower.contains("exception") || lower.contains("failed")
            || lower.contains("unable to deliver") || lower.contains("attempt")
            || lower.contains("return to sender") || lower.contains("returned")
            || lower.contains("delayed") || lower.contains("refused")
            || lower.contains("échec") || lower.contains("echec")
            || lower.contains("reporté") || lower.contains("held") {
            return .exception
        }
        if lower.contains("out for delivery") || lower.contains("with courier")
            || lower.contains("ready for pickup") || lower.contains("awaiting pickup")
            || lower.contains("available for pickup") || lower.contains("locker")
            || lower.contains("consigne") || lower.contains("point relais")
            || lower.contains("en cours de livraison") {
            return .outForDelivery
        }
        if lower.contains("electronic information") || lower.contains("information received")
            || lower.contains("pre-advice") || lower.contains("données reçues")
            || lower.contains("label created") {
            return .ordered
        }
        if lower.contains("successfully delivered") || lower.contains("delivered to recipient")
            || lower.range(of: "\\bdelivered\\b", options: .regularExpression) != nil
            || lower.range(of: "\\blivr[eé]e?\\b", options: .regularExpression) != nil {
            return .delivered
        }
        if lower.contains("shipped") || lower.contains("picked up")
            || lower.contains("accepted") || lower.contains("dispatched")
            || lower.contains("pris en charge") {
            return .shipped
        }
        return .inTransit
    }

    func health(baseURL: String) async throws -> (health: ServerHealth, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let url = try makeURL(base, path: "/health")
            var req = URLRequest(url: url)
            req.timeoutInterval = 5
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                throw TrackingClientError.badURL
            }
            return try JSONDecoder().decode(ServerHealth.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func track(baseURL: String, number: String, carrierId: String?, force: Bool = false) async throws -> (response: ServerTrackResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let url = try makeURL(base, path: "/track")
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var payload: [String: Any] = ["number": number, "force": force]
            if let carrierId, !carrierId.isEmpty {
                payload["carrier"] = carrierId
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                throw TrackingClientError.badURL
            }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Impossible d'interroger le suivi."))
            }
            return try JSONDecoder().decode(ServerTrackResponse.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func trackBatch(baseURL: String, items: [(number: String, carrierId: String)], force: Bool = false) async throws -> (results: [ServerTrackResponse], usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let url = try makeURL(base, path: "/track/batch")
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.timeoutInterval = 35
            let payloadItems = items.map { ["number": $0.number, "carrier": $0.carrierId] }
            let payload: [String: Any] = ["items": payloadItems, "force": force]
            req.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Actualisation groupée impossible."))
            }
            return try JSONDecoder().decode(ServerBatchResponse.self, from: data).results
        }
        return (res.value, res.usedBaseURL)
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
            let st = Self.classifyCainiaoText(desc)
            return EtapeColis(date: date, titre: String(desc.prefix(80)), detail: desc, lieu: (item["city"] as? String) ?? "", statut: st)
        }
    }

    func gmailStatus(baseURL: String) async throws -> (status: GmailStatusResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let url = try makeURL(base, path: "/gmail/status")
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                throw TrackingClientError.serverError("Statut Gmail indisponible.")
            }
            return try JSONDecoder().decode(GmailStatusResponse.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func gmailConnect(baseURL: String, email: String, appPassword: String) async throws -> (status: GmailStatusResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let url = try makeURL(base, path: "/gmail/connect")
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
        return (res.value, res.usedBaseURL)
    }

    func gmailSync(baseURL: String, days: Int = 45) async throws -> (sync: GmailSyncResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let url = try makeURL(base, path: "/gmail/sync")
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.timeoutInterval = 58
            req.httpBody = try JSONEncoder().encode(["days": days])
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Synchronisation Gmail échouée."))
            }
            return try JSONDecoder().decode(GmailSyncResponse.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func gmailDisconnect(baseURL: String) async throws -> (status: GmailStatusResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let url = try makeURL(base, path: "/gmail/disconnect")
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                throw TrackingClientError.serverError("Déconnexion Gmail échouée.")
            }
            return try JSONDecoder().decode(GmailStatusResponse.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }
}
