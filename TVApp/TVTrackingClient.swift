import Foundation

struct TVServerHealth: Decodable {
    let status: String
    let service: String?
    let version: String?
    let protected: Bool?
}

struct TVServerSyncResponse: Decodable {
    let parcels: [Colis]
    let deleted_ids: [String: String]?
    let updated_at: String?
}

struct TVServerEvent: Decodable {
    let date: String
    let title: String
    let description: String
    let location: String
    let status: String
    let lat: Double?
    let lon: Double?
}

struct TVServerTrackResponse: Decodable {
    let tracking_number: String
    let carrier: String
    let carrier_name: String
    let status: String
    let progress: Double
    let eta: String?
    let current_location: String
    let latitude: Double?
    let longitude: Double?
    let events: [TVServerEvent]
    let tracking_url: String?
    let source: String?
    let live: Bool?
    let note: String?
}

struct TVServerBatchResponse: Decodable {
    let results: [TVServerTrackResponse]
}

struct TVPairStartResponse: Decodable {
    let id: String
    let code: String
    let device_secret: String
    let expires_in: Int
}

struct TVPairStatusResponse: Decodable {
    let status: String
    let token: String?
    let role: String?
}

enum TVClientError: LocalizedError {
    case invalidURL
    case unauthorized
    case pairingUnsupported
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Adresse du serveur invalide."
        case .unauthorized:
            return "Session expirée ou révoquée. Jumelez à nouveau cet Apple TV."
        case .pairingUnsupported:
            return "Le serveur actuel ne gère pas encore le jumelage Apple TV."
        case .serverError(let msg):
            return msg
        }
    }
}

actor TVTrackingClient {
    static let lanDefaultURL = "http://192.168.10.100:8795"
    static let tailscaleDefaultURL = "http://100.82.95.81:8795"
    static let maxBatchSize = 30

    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: cfg)
    }

    static func isoDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { dec in
            let c = try dec.singleValueContainer()
            let str = try c.decode(String.self)
            if let d = parseISODate(str) { return d }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Date ISO invalide: \(str)")
        }
        return decoder
    }

    static func parseISODate(_ value: String) -> Date? {
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: value) { return d }

        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        if let d = f2.date(from: value) { return d }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return df.date(from: value)
    }

    static func chunkItems<T>(_ items: [T], maxSize: Int = maxBatchSize) -> [[T]] {
        guard maxSize > 0, !items.isEmpty else { return [] }
        var chunks: [[T]] = []
        var idx = 0
        while idx < items.count {
            let end = min(idx + maxSize, items.count)
            chunks.append(Array(items[idx..<end]))
            idx = end
        }
        return chunks
    }

    private func makeURL(base: String, path: String) throws -> URL {
        let cleaned = base.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleaned.isEmpty, let url = URL(string: cleaned + path) else {
            throw TVClientError.invalidURL
        }
        return url
    }

    private func applyAuth(_ request: inout URLRequest, token: String?) {
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
    }

    func fetchHealth(baseURL: String) async throws -> TVServerHealth {
        let url = try makeURL(base: baseURL, path: "/health")
        let (data, resp) = try await session.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw TVClientError.serverError("Serveur Kargo injoignable.")
        }
        return try JSONDecoder().decode(TVServerHealth.self, from: data)
    }

    func fetchSyncedParcels(baseURL: String, token: String?) async throws -> [Colis] {
        let url = try makeURL(base: baseURL, path: "/sync/parcels")
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyAuth(&req, token: token)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw TVClientError.serverError("Réponse serveur invalide.")
        }
        if http.statusCode == 401 { throw TVClientError.unauthorized }
        guard (200...299).contains(http.statusCode) else {
            throw TVClientError.serverError("Erreur serveur (\(http.statusCode)).")
        }
        let decoded = try Self.isoDecoder().decode(TVServerSyncResponse.self, from: data)
        return decoded.parcels
    }

    func trackSingle(baseURL: String, token: String?, number: String, carrier: String?, force: Bool = true) async throws -> TVServerTrackResponse {
        let url = try makeURL(base: baseURL, path: "/track")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyAuth(&req, token: token)
        var body: [String: Any] = ["number": number, "force": force]
        if let carrier, !carrier.isEmpty { body["carrier"] = carrier }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw TVClientError.serverError("Réponse serveur invalide.")
        }
        if http.statusCode == 401 { throw TVClientError.unauthorized }
        guard (200...299).contains(http.statusCode) else {
            throw TVClientError.serverError("Erreur suivi (\(http.statusCode)).")
        }
        return try JSONDecoder().decode(TVServerTrackResponse.self, from: data)
    }

    func trackBatch(baseURL: String, token: String?, parcels: [Colis], force: Bool = true) async throws -> [TVServerTrackResponse] {
        let active = parcels.filter { !$0.archive && !$0.estDemo }
        let chunks = Self.chunkItems(active, maxSize: Self.maxBatchSize)
        var allResults: [TVServerTrackResponse] = []
        let url = try makeURL(base: baseURL, path: "/track/batch")

        for chunk in chunks {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            applyAuth(&req, token: token)
            let items = chunk.map { ["number": $0.numeroSuivi, "carrier": $0.transporteurId] }
            req.httpBody = try JSONSerialization.data(withJSONObject: ["items": items, "force": force])
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { continue }
            if http.statusCode == 401 { throw TVClientError.unauthorized }
            if (200...299).contains(http.statusCode) {
                let batch = try JSONDecoder().decode(TVServerBatchResponse.self, from: data)
                allResults.append(contentsOf: batch.results)
            }
        }
        return allResults
    }

    func startPairing(baseURL: String, deviceName: String = "Apple TV") async throws -> TVPairStartResponse {
        let url = try makeURL(base: baseURL, path: "/auth/pair/start")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["device_name": deviceName])
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw TVClientError.serverError("Réponse serveur invalide.")
        }
        if http.statusCode == 404 { throw TVClientError.pairingUnsupported }
        guard (200...299).contains(http.statusCode) else {
            throw TVClientError.serverError("Impossible de démarrer le jumelage (\(http.statusCode)).")
        }
        return try JSONDecoder().decode(TVPairStartResponse.self, from: data)
    }

    func checkPairingStatus(baseURL: String, id: String, deviceSecret: String) async throws -> TVPairStatusResponse {
        let url = try makeURL(base: baseURL, path: "/auth/pair/status")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "id": id,
            "device_secret": deviceSecret
        ])
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw TVClientError.serverError("Réponse serveur invalide.")
        }
        if http.statusCode == 404 { throw TVClientError.pairingUnsupported }
        guard (200...299).contains(http.statusCode) else {
            throw TVClientError.serverError("Erreur statut jumelage (\(http.statusCode)).")
        }
        return try JSONDecoder().decode(TVPairStatusResponse.self, from: data)
    }
}
