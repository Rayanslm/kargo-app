import Foundation

struct ServerHealth: Decodable {
    let status: String
    let service: String?
    let version: String?
    let carriers: Int?
    let gmail_connected: Bool?
    let protected: Bool?
}

struct ServerAuthStatus: Decodable {
    let protected: Bool
    let updated_at: String?
}

struct ServerAPIKeysStatus: Decodable {
    let laposte_configured: Bool
    let track17_configured: Bool
}

struct ServerGeocodeResponse: Decodable {
    let place: String
    let lat: Double
    let lon: Double
}

struct ServerWatcherStatus: Decodable {
    let enabled: Bool
    let ntfy_url: String
    let webhook_url: String
    let check_gmail: Bool
    let check_parcels: Bool
    let last_run: String?
    let last_summary: String?
    let last_error: String?
    let last_alerts_count: Int
    let tracked_count: Int
}

struct ServerWatcherRunResult: Decodable {
    let ran: Bool
    let checked_parcels: Int
    let gmail_checked: Bool
    let new_gmail_count: Int?
    let alerts_sent: Int
    let summary: String?
    let error: String?
    let ran_at: String
}

struct ServerSyncPayload: Codable {
    let parcels: [Colis]
    let deleted_ids: [String: String]
}

struct ServerSyncResponse: Decodable {
    let parcels: [Colis]
    let deleted_ids: [String: String]
    let updated_at: String?
    var proofs: ServerProofsStatus? = nil
}

struct ServerProofsStatus: Decodable, Hashable {
    let derniere_purge: String?
    let derniere_purge_supprimes: Int?
    let nb_preuves: Int?
}

struct ServerEvent: Decodable {
    let date: String
    let title: String
    let description: String
    let location: String
    let status: String
    let lat: Double?
    let lon: Double?
    var source: String? = nil
    var is_handoff: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case date, title, description, location, status, lat, lon, source, is_handoff
    }

    init(
        date: String,
        title: String,
        description: String,
        location: String,
        status: String,
        lat: Double?,
        lon: Double?,
        source: String? = nil,
        is_handoff: Bool? = nil
    ) {
        self.date = date
        self.title = title
        self.description = description
        self.location = location
        self.status = status
        self.lat = lat
        self.lon = lon
        self.source = source
        self.is_handoff = is_handoff
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date)
        title = try c.decode(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        location = try c.decodeIfPresent(String.self, forKey: .location) ?? ""
        status = try c.decode(String.self, forKey: .status)
        lat = try c.decodeIfPresent(Double.self, forKey: .lat)
        lon = try c.decodeIfPresent(Double.self, forKey: .lon)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        is_handoff = try c.decodeIfPresent(Bool.self, forKey: .is_handoff)
    }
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
    var driver_lat: Double? = nil
    var driver_lon: Double? = nil
    var driver_stops_remaining: Int? = nil
    var driver_window: String? = nil
    var driver_live_url: String? = nil
    var pod_photo_url: String? = nil
    var pod_portal_url: String? = nil
    var pod_caption: String? = nil

    enum CodingKeys: String, CodingKey {
        case tracking_number, carrier, carrier_name, status, progress, eta
        case current_location, latitude, longitude, events, tracking_url, source, live, note
        case driver_lat, driver_lon, driver_stops_remaining, driver_window, driver_live_url
        case pod_photo_url, pod_portal_url, pod_caption
    }

    init(
        tracking_number: String,
        carrier: String,
        carrier_name: String,
        status: String,
        progress: Double,
        eta: String?,
        current_location: String,
        latitude: Double?,
        longitude: Double?,
        events: [ServerEvent],
        tracking_url: String?,
        source: String,
        live: Bool,
        note: String?,
        driver_lat: Double? = nil,
        driver_lon: Double? = nil,
        driver_stops_remaining: Int? = nil,
        driver_window: String? = nil,
        driver_live_url: String? = nil,
        pod_photo_url: String? = nil,
        pod_portal_url: String? = nil,
        pod_caption: String? = nil
    ) {
        self.tracking_number = tracking_number
        self.carrier = carrier
        self.carrier_name = carrier_name
        self.status = status
        self.progress = progress
        self.eta = eta
        self.current_location = current_location
        self.latitude = latitude
        self.longitude = longitude
        self.events = events
        self.tracking_url = tracking_url
        self.source = source
        self.live = live
        self.note = note
        self.driver_lat = driver_lat
        self.driver_lon = driver_lon
        self.driver_stops_remaining = driver_stops_remaining
        self.driver_window = driver_window
        self.driver_live_url = driver_live_url
        self.pod_photo_url = pod_photo_url
        self.pod_portal_url = pod_portal_url
        self.pod_caption = pod_caption
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tracking_number = try c.decode(String.self, forKey: .tracking_number)
        carrier = try c.decode(String.self, forKey: .carrier)
        carrier_name = try c.decode(String.self, forKey: .carrier_name)
        status = try c.decode(String.self, forKey: .status)
        progress = try c.decode(Double.self, forKey: .progress)
        eta = try c.decodeIfPresent(String.self, forKey: .eta)
        current_location = try c.decodeIfPresent(String.self, forKey: .current_location) ?? ""
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        events = try c.decodeIfPresent([ServerEvent].self, forKey: .events) ?? []
        tracking_url = try c.decodeIfPresent(String.self, forKey: .tracking_url)
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "official_link"
        live = try c.decodeIfPresent(Bool.self, forKey: .live) ?? false
        note = try c.decodeIfPresent(String.self, forKey: .note)
        driver_lat = try c.decodeIfPresent(Double.self, forKey: .driver_lat)
        driver_lon = try c.decodeIfPresent(Double.self, forKey: .driver_lon)
        driver_stops_remaining = try c.decodeIfPresent(Int.self, forKey: .driver_stops_remaining)
        driver_window = try c.decodeIfPresent(String.self, forKey: .driver_window)
        driver_live_url = try c.decodeIfPresent(String.self, forKey: .driver_live_url)
        pod_photo_url = try c.decodeIfPresent(String.self, forKey: .pod_photo_url)
        pod_portal_url = try c.decodeIfPresent(String.self, forKey: .pod_portal_url)
        pod_caption = try c.decodeIfPresent(String.self, forKey: .pod_caption)
    }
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
    let pickup_code: String?
    let pickup_deadline: String?
    let pickup_location: String?
    let pickup_lat: Double?
    let pickup_lon: Double?
    var delivery_window: String? = nil
    var stops_remaining: Int? = nil
    var live_tracking_url: String? = nil
    var pod_photo_url: String? = nil
    var pod_portal_url: String? = nil
    var pod_photo_data_base64: String? = nil
    var pod_caption: String? = nil

    var id: String { tracking_number }

    enum CodingKeys: String, CodingKey {
        case tracking_number, carrier, carrier_name, merchant, title
        case email_subject, email_date, tracking_url
        case pickup_code, pickup_deadline, pickup_location, pickup_lat, pickup_lon
        case delivery_window, stops_remaining, live_tracking_url
        case pod_photo_url, pod_portal_url, pod_photo_data_base64, pod_caption
    }

    init(
        tracking_number: String,
        carrier: String,
        carrier_name: String,
        merchant: String,
        title: String,
        email_subject: String,
        email_date: String,
        tracking_url: String?,
        pickup_code: String?,
        pickup_deadline: String?,
        pickup_location: String?,
        pickup_lat: Double?,
        pickup_lon: Double?,
        delivery_window: String? = nil,
        stops_remaining: Int? = nil,
        live_tracking_url: String? = nil,
        pod_photo_url: String? = nil,
        pod_portal_url: String? = nil,
        pod_photo_data_base64: String? = nil,
        pod_caption: String? = nil
    ) {
        self.tracking_number = tracking_number
        self.carrier = carrier
        self.carrier_name = carrier_name
        self.merchant = merchant
        self.title = title
        self.email_subject = email_subject
        self.email_date = email_date
        self.tracking_url = tracking_url
        self.pickup_code = pickup_code
        self.pickup_deadline = pickup_deadline
        self.pickup_location = pickup_location
        self.pickup_lat = pickup_lat
        self.pickup_lon = pickup_lon
        self.delivery_window = delivery_window
        self.stops_remaining = stops_remaining
        self.live_tracking_url = live_tracking_url
        self.pod_photo_url = pod_photo_url
        self.pod_portal_url = pod_portal_url
        self.pod_photo_data_base64 = pod_photo_data_base64
        self.pod_caption = pod_caption
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tracking_number = try c.decode(String.self, forKey: .tracking_number)
        carrier = try c.decode(String.self, forKey: .carrier)
        carrier_name = try c.decode(String.self, forKey: .carrier_name)
        merchant = try c.decode(String.self, forKey: .merchant)
        title = try c.decode(String.self, forKey: .title)
        email_subject = try c.decode(String.self, forKey: .email_subject)
        email_date = try c.decode(String.self, forKey: .email_date)
        tracking_url = try c.decodeIfPresent(String.self, forKey: .tracking_url)
        pickup_code = try c.decodeIfPresent(String.self, forKey: .pickup_code)
        pickup_deadline = try c.decodeIfPresent(String.self, forKey: .pickup_deadline)
        pickup_location = try c.decodeIfPresent(String.self, forKey: .pickup_location)
        pickup_lat = try c.decodeIfPresent(Double.self, forKey: .pickup_lat)
        pickup_lon = try c.decodeIfPresent(Double.self, forKey: .pickup_lon)
        delivery_window = try c.decodeIfPresent(String.self, forKey: .delivery_window)
        stops_remaining = try c.decodeIfPresent(Int.self, forKey: .stops_remaining)
        live_tracking_url = try c.decodeIfPresent(String.self, forKey: .live_tracking_url)
        pod_photo_url = try c.decodeIfPresent(String.self, forKey: .pod_photo_url)
        pod_portal_url = try c.decodeIfPresent(String.self, forKey: .pod_portal_url)
        pod_photo_data_base64 = try c.decodeIfPresent(String.self, forKey: .pod_photo_data_base64)
        pod_caption = try c.decodeIfPresent(String.self, forKey: .pod_caption)
    }
}

struct GmailSyncResponse: Decodable {
    let scanned: Int
    let parcels: [GmailParcelDTO]
    let synced_at: String
}

enum TrackingClientError: LocalizedError {
    case badURL
    case unauthorized
    case clientError(statusCode: Int, message: String)
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "Adresse du serveur invalide."
        case .unauthorized: return "Jeton Bearer requis ou invalide. Vérifie Réglages › Sécurité du serveur."
        case .clientError(_, let msg): return msg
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

    static func isoEncoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .custom { date, encoder in
            let fmt = ISO8601DateFormatter()
            fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var container = encoder.singleValueContainer()
            try container.encode(fmt.string(from: date))
        }
        return enc
    }

    static func isoDecoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let str = try? container.decode(String.self) {
                return Self.parseDate(str)
            }
            if let num = try? container.decode(Double.self), num.isFinite {
                return Date(timeIntervalSinceReferenceDate: num)
            }
            return .distantPast
        }
        return dec
    }

    private func cleanBase(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func candidateBases(primary: String) -> [String] {
        let p = cleanBase(primary)
        let def = cleanBase(Self.defaultServerURL)
        let lan = cleanBase(Self.lanServerURL)
        guard !p.isEmpty else { return [def, lan] }
        // N'autorise le fallback LAN/Tailscale que pour le serveur par défaut
        // afin de ne jamais envoyer le jeton Bearer vers un autre hôte si l'utilisateur a configuré un serveur personnalisé.
        if p == def || p == lan {
            var list: [String] = [p]
            for alt in [def, lan] where !list.contains(alt) {
                list.append(alt)
            }
            return list
        }
        return [p]
    }

    private func makeURL(_ base: String, path: String) throws -> URL {
        guard let url = URL(string: cleanBase(base) + path) else { throw TrackingClientError.badURL }
        return url
    }

    private func makeRequest(_ base: String, path: String, method: String = "GET", timeout: TimeInterval = 14, tokenOverride: String? = nil) throws -> URLRequest {
        let url = try makeURL(base, path: path)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        let token = tokenOverride ?? KeychainHelper.chargerToken()
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return req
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
                switch err {
                case .serverError, .clientError, .unauthorized:
                    throw err
                case .badURL:
                    lastError = err
                }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    static func parseDate(_ raw: String) -> Date {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .distantPast }
        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso1.date(from: trimmed) { return d }
        let iso2 = ISO8601DateFormatter()
        if let d = iso2.date(from: trimmed) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let d = df.date(from: trimmed) { return d }
        df.dateFormat = "yyyy-MM-dd"
        if let d = df.date(from: trimmed) { return d }
        return .distantPast
    }

    static func classifyCainiaoText(_ desc: String) -> StatutColis {
        DirectTrackingEngine.classifyStatus(desc).status
    }

    // --- Santé & Auth ---

    func health(baseURL: String) async throws -> (health: ServerHealth, usedBaseURL: String, latenceMs: Int, route: String) {
        let horloge = ContinuousClock()
        var latence = 0
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let req = try makeRequest(base, path: "/health", timeout: 5)
            let debut = horloge.now
            let (data, resp) = try await session.data(for: req)
            let duree = horloge.now - debut
            latence = Int(Double(duree.components.seconds) * 1000 + Double(duree.components.attoseconds) / 1e15)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                throw TrackingClientError.badURL
            }
            return try JSONDecoder().decode(ServerHealth.self, from: data)
        }
        return (res.value, res.usedBaseURL, max(latence, 1), Self.routePour(res.usedBaseURL))
    }

    /// Route réseau dérivée de l'URL active : LAN, Tailscale ou Personnalisée.
    static func routePour(_ url: String) -> String {
        let hote = (URL(string: url)?.host ?? url).lowercased()
        if hote.hasPrefix("100.") || hote.hasSuffix(".ts.net") { return "Tailscale" }
        if hote.hasPrefix("192.168.") || hote.hasPrefix("10.") || hote.hasPrefix("172.") || hote.hasSuffix(".local") { return "LAN" }
        return "Personnalisée"
    }

    func authStatus(baseURL: String) async throws -> (status: ServerAuthStatus, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let req = try makeRequest(base, path: "/auth/status", timeout: 6)
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                throw TrackingClientError.serverError("Statut de sécurité indisponible.")
            }
            return try JSONDecoder().decode(ServerAuthStatus.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func configureAuth(baseURL: String, action: String, token: String? = nil, currentToken: String? = nil) async throws -> (status: ServerAuthStatus, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/auth/configure", method: "POST", tokenOverride: currentToken)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var body: [String: String] = ["action": action]
            if let token { body["token"] = token }
            req.httpBody = try JSONEncoder().encode(body)
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                throw TrackingClientError.badURL
            }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Configuration sécurité échouée."))
            }
            return try JSONDecoder().decode(ServerAuthStatus.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    // --- Clés API transporteurs ---

    func keysStatus(baseURL: String) async throws -> (status: ServerAPIKeysStatus, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let req = try makeRequest(base, path: "/keys/status")
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Statut des clés API indisponible."))
            }
            return try JSONDecoder().decode(ServerAPIKeysStatus.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func setAPIKeys(baseURL: String, laposteKey: String?, track17Key: String?) async throws -> (status: ServerAPIKeysStatus, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/keys/set", method: "POST")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var payload: [String: String] = [:]
            if let laposteKey { payload["laposte_key"] = laposteKey }
            if let track17Key { payload["track17_key"] = track17Key }
            req.httpBody = try JSONEncoder().encode(payload)
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Enregistrement des clés API échoué."))
            }
            return try JSONDecoder().decode(ServerAPIKeysStatus.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    // --- Géocodage haute précision ---

    func geocode(baseURL: String, place: String, exact: Bool = true) async throws -> (coords: ServerGeocodeResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/geocode", method: "POST", timeout: 10)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: ["place": place, "exact": exact])
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Lieu introuvable."))
            }
            return try JSONDecoder().decode(ServerGeocodeResponse.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    // --- Synchro multi-appareils ---

    func syncParcels(baseURL: String, parcels: [Colis], deletedIds: [String: String]) async throws -> (sync: ServerSyncResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/sync/parcels", method: "POST", timeout: 20)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body = ServerSyncPayload(parcels: parcels, deleted_ids: deletedIds)
            req.httpBody = try Self.isoEncoder().encode(body)
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Synchronisation multi-appareils échouée."))
            }
            return try Self.isoDecoder().decode(ServerSyncResponse.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    // --- Prédiction IA (Gemini côté minipc) ---

    func predireArrivee(baseURL: String, colis c: Colis, force: Bool = false) async throws -> (prediction: PredictionIA, usedBaseURL: String) {
        let iso = ISO8601DateFormatter()
        var payload: [String: Any] = [
            "nom": c.nom,
            "transporteur": c.transporteur.nom,
            "statut": c.statut.libelle,
            "numeroSuivi": c.numeroSuivi,
            "dateCommande": iso.string(from: c.dateAjout),
            "lieuActuel": c.lieuActuel,
            "adresseRelais": c.noteRelais ?? "",
            "marchand": c.marchand,
            "estRetour": c.estRetour,
            "force": force,
            "evenements": c.etapes.sorted { $0.date > $1.date }.prefix(25).map { e in
                ["date": iso.string(from: e.date), "lieu": e.lieu, "description": e.detail.isEmpty ? e.titre : "\(e.titre) — \(e.detail)"]
            }
        ]
        if let d = c.dateLivraisonEstimee { payload["dateLivraisonEstimee"] = iso.string(from: d) }
        var envoi: [String: Any] = ["colis": payload, "force": force]
        if let h = HistoriquePredictionsIA.historique(transporteur: c.transporteur.nom) {
            envoi["historiqueTransporteur"] = [
                "transporteur": h.transporteur,
                "nbLivraisons": h.nbLivraisons,
                "ecartMoyenHeures": h.ecartMoyenHeures,
                "tauxExact24h": h.tauxExact24h
            ]
        }
        payload = envoi
        let body = try JSONSerialization.data(withJSONObject: payload)
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/ai/predict", method: "POST", timeout: 60)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Prédiction IA indisponible."))
            }
            return try JSONDecoder().decode(PredictionIA.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    // --- Preuves photo de dépôt chiffrées ---

    private func proofPath(_ nomFichier: String) -> String {
        let propre = (nomFichier as NSString).lastPathComponent
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "._-")
        let enc = propre.addingPercentEncoding(withAllowedCharacters: allowed) ?? propre
        return "/sync/proofs/\(enc)"
    }

    func uploadPreuve(baseURL: String, nomFichier: String, data: Data) async throws -> (ok: Bool, usedBaseURL: String) {
        let path = proofPath(nomFichier)
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: path, method: "POST", timeout: 30)
            req.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
            req.httpBody = data
            let (respData, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                let msg = decodeError(respData, fallback: "Envoi de la preuve impossible.")
                if (400..<500).contains(http.statusCode), http.statusCode != 408, http.statusCode != 429 {
                    throw TrackingClientError.clientError(statusCode: http.statusCode, message: msg)
                }
                throw TrackingClientError.serverError(msg)
            }
            return true
        }
        return (res.value, res.usedBaseURL)
    }

    func telechargerPreuve(baseURL: String, nomFichier: String) async throws -> (data: Data?, usedBaseURL: String) {
        let path = proofPath(nomFichier)
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let req = try makeRequest(base, path: path, method: "GET", timeout: 30)
            let (respData, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            if http.statusCode == 404 { return nil as Data? }
            guard http.statusCode == 200, !respData.isEmpty else {
                throw TrackingClientError.serverError(decodeError(respData, fallback: "Téléchargement de la preuve impossible."))
            }
            return respData
        }
        return (res.value, res.usedBaseURL)
    }

    func supprimerPreuveServeur(baseURL: String, nomFichier: String) async throws -> (ok: Bool, usedBaseURL: String) {
        let path = proofPath(nomFichier)
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let req = try makeRequest(base, path: path, method: "DELETE", timeout: 20)
            let (respData, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            if http.statusCode == 404 { return true }
            guard http.statusCode == 200 else {
                let msg = decodeError(respData, fallback: "Suppression distante de la preuve impossible.")
                if (400..<500).contains(http.statusCode), http.statusCode != 408, http.statusCode != 429 {
                    throw TrackingClientError.clientError(statusCode: http.statusCode, message: msg)
                }
                throw TrackingClientError.serverError(msg)
            }
            return true
        }
        return (res.value, res.usedBaseURL)
    }

    // --- Watcher push 15 min ---

    func watcherStatus(baseURL: String) async throws -> (status: ServerWatcherStatus, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let req = try makeRequest(base, path: "/watcher/status")
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Statut surveillance indisponible."))
            }
            return try JSONDecoder().decode(ServerWatcherStatus.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func configureWatcher(baseURL: String, enabled: Bool, ntfyURL: String, webhookURL: String, checkGmail: Bool, checkParcels: Bool) async throws -> (status: ServerWatcherStatus, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/watcher/config", method: "POST")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let payload: [String: Any] = [
                "enabled": enabled,
                "ntfy_url": ntfyURL,
                "webhook_url": webhookURL,
                "check_gmail": checkGmail,
                "check_parcels": checkParcels,
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Configuration surveillance échouée."))
            }
            return try JSONDecoder().decode(ServerWatcherStatus.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func runWatcherNow(baseURL: String) async throws -> (result: ServerWatcherRunResult, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/watcher/run", method: "POST", timeout: 55)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data("{}".utf8)
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Exécution surveillance échouée."))
            }
            return try JSONDecoder().decode(ServerWatcherRunResult.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    // --- Suivi colis ---

    func track(baseURL: String, number: String, carrierId: String?, force: Bool = false) async throws -> (response: ServerTrackResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/track", method: "POST")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var payload: [String: Any] = ["number": number, "force": force]
            if let carrierId, !carrierId.isEmpty {
                payload["carrier"] = carrierId
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Impossible d'interroger le suivi."))
            }
            return try JSONDecoder().decode(ServerTrackResponse.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func trackBatch(baseURL: String, items: [(number: String, carrierId: String)], force: Bool = false) async throws -> (results: [ServerTrackResponse], usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/track/batch", method: "POST", timeout: 35)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let payloadItems = items.map { ["number": $0.number, "carrier": $0.carrierId] }
            let payload: [String: Any] = ["items": payloadItems, "force": force]
            req.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Actualisation groupée impossible."))
            }
            return try JSONDecoder().decode(ServerBatchResponse.self, from: data).results
        }
        return (res.value, res.usedBaseURL)
    }

    /// Fallback direct Cainiao quand le mini-PC est hors ligne.
    func trackCainiaoDirect(number: String) async -> [EtapeColis] {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#")
        guard let encoded = number.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: "https://global.cainiao.com/global/detail.json?mailNos=\(encoded)&lang=fr-FR&language=fr-FR") else {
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
            let desc = (item["standerdDesc"] as? String) ?? (item["desc"] as? String) ?? ""
            guard !desc.isEmpty else { return nil }
            let ts = (item["time"] as? Double) ?? 0
            let date: Date
            if ts > 1e11 {
                date = Date(timeIntervalSince1970: ts / 1000.0)
            } else if ts > 1e9 {
                date = Date(timeIntervalSince1970: ts)
            } else if let str = item["timeStr"] as? String {
                date = Self.parseDate(str)
            } else {
                date = .distantPast
            }
            let st = Self.classifyCainiaoText(desc)
            let handoff = DirectTrackingEngine.estTransfertTransporteur(desc)
            return EtapeColis(
                date: date,
                titre: String(desc.prefix(80)),
                detail: desc,
                lieu: (item["city"] as? String) ?? "",
                statut: st,
                source: "Cainiao",
                estTransfert: handoff ? true : nil
            )
        }
    }

    // --- Gmail ---

    func gmailStatus(baseURL: String) async throws -> (status: GmailStatusResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            let req = try makeRequest(base, path: "/gmail/status")
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError("Statut Gmail indisponible.")
            }
            return try JSONDecoder().decode(GmailStatusResponse.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func gmailConnect(baseURL: String, email: String, appPassword: String) async throws -> (status: GmailStatusResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/gmail/connect", method: "POST")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(["email": email, "app_password": appPassword])
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Connexion Gmail échouée."))
            }
            return try JSONDecoder().decode(GmailStatusResponse.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func gmailSync(baseURL: String, days: Int = 45) async throws -> (sync: GmailSyncResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/gmail/sync", method: "POST", timeout: 58)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(["days": days])
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError(decodeError(data, fallback: "Synchronisation Gmail échouée."))
            }
            return try JSONDecoder().decode(GmailSyncResponse.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }

    func gmailDisconnect(baseURL: String) async throws -> (status: GmailStatusResponse, usedBaseURL: String) {
        let res = try await executeWithFallback(baseURL: baseURL) { base in
            var req = try makeRequest(base, path: "/gmail/disconnect", method: "POST")
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw TrackingClientError.badURL }
            if http.statusCode == 401 { throw TrackingClientError.unauthorized }
            guard http.statusCode == 200 else {
                throw TrackingClientError.serverError("Déconnexion Gmail échouée.")
            }
            return try JSONDecoder().decode(GmailStatusResponse.self, from: data)
        }
        return (res.value, res.usedBaseURL)
    }
}
