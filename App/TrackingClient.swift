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
    let pickup_code: String?
    let pickup_deadline: String?
    let pickup_location: String?
    let pickup_lat: Double?
    let pickup_lon: Double?

    var id: String { tracking_number }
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
        if lower.contains("non livr") || lower.contains("non-livr")
            || lower.contains("pas livr") || lower.contains("pas encore livr")
            || lower.contains("non distribu") || lower.contains("impossible de livrer") {
            return .exception
        }
        if lower.contains("successfully delivered") || lower.contains("delivered to recipient")
            || lower.range(of: "\\bdelivered\\b", options: .regularExpression) != nil
            || lower.range(of: "\\blivr[eé]e?s?\\b", options: .regularExpression) != nil {
            return .delivered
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
        if lower.contains("shipped") || lower.contains("picked up")
            || lower.contains("accepted") || lower.contains("dispatched")
            || lower.contains("pris en charge") {
            return .shipped
        }
        return .inTransit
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
            return EtapeColis(date: date, titre: String(desc.prefix(80)), detail: desc, lieu: (item["city"] as? String) ?? "", statut: st)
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
