import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

enum GmailOAuthError: LocalizedError {
    case clientIdManquant
    case annule
    case callbackInvalide
    case echangeJetonImpossible(String)
    case nonConnecte
    case apiErreur(String)

    var errorDescription: String? {
        switch self {
        case .clientIdManquant:
            return "Configure ton Client ID OAuth iOS Google dans Réglages › Gmail pour activer la connexion directe."
        case .annule:
            return "Connexion Gmail annulée."
        case .callbackInvalide:
            return "Réponse OAuth Google invalide ou incomplète."
        case .echangeJetonImpossible(let msg):
            return "Impossible d'obtenir le jeton Google : \(msg)"
        case .nonConnecte:
            return "Connecte d'abord ton compte Gmail."
        case .apiErreur(let msg):
            return "Erreur API Gmail : \(msg)"
        }
    }
}

/// Service Gmail OAuth 2.0 PKCE natif (scope `gmail.readonly`, zéro serveur requis).
@MainActor
final class GmailOAuthService: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = GmailOAuthService()

    private static let authEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    private static let tokenEndpoint = "https://oauth2.googleapis.com/token"
    private static let revokeEndpoint = "https://oauth2.googleapis.com/revoke"
    private static let gmailAPIBase = "https://gmail.googleapis.com/gmail/v1/users/me"
    private static let scope = "https://www.googleapis.com/auth/gmail.readonly"

    private static let lastSyncKey = "kargo_gmail_oauth_last_sync_v1"
    private static let foundCountKey = "kargo_gmail_oauth_found_count_v1"
    private static let lastErrorKey = "kargo_gmail_oauth_last_error_v1"

    private let session: URLSession
    private var activeAuthSession: ASWebAuthenticationSession?

    override init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 45
        self.session = URLSession(configuration: cfg)
        super.init()
    }

    // MARK: - Configuration Client ID & État

    var clientIdActuel: String? {
        if let saved = KeychainHelper.charger(.gmailOAuthClientId), !saved.isEmpty {
            return saved
        }
        if let bundled = Bundle.main.object(forInfoDictionaryKey: "KargoGoogleOAuthClientID") as? String {
            let trimmed = bundled.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !trimmed.hasPrefix("YOUR_") {
                return trimmed
            }
        }
        return nil
    }

    var estConfigure: Bool {
        clientIdActuel != nil
    }

    func sauvegarderClientId(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty {
            KeychainHelper.supprimer(.gmailOAuthClientId)
        } else {
            KeychainHelper.sauvegarder(clean, pour: .gmailOAuthClientId)
        }
    }

    func redirectURI(pour clientId: String) -> (scheme: String, uri: String) {
        let suffix = ".apps.googleusercontent.com"
        if clientId.hasSuffix(suffix) {
            let prefix = String(clientId.dropLast(suffix.count))
            let scheme = "com.googleusercontent.apps.\(prefix)"
            return (scheme, "\(scheme):/oauth2redirect")
        }
        return ("kargo", "kargo://oauth2redirect")
    }

    var estConnecte: Bool {
        KeychainHelper.charger(.gmailAccessToken) != nil || KeychainHelper.charger(.gmailRefreshToken) != nil
    }

    func statutLocal() -> GmailStatusResponse {
        guard estConnecte else {
            return GmailStatusResponse(
                connected: false,
                email_masked: nil,
                last_sync: nil,
                found_count: 0,
                error: UserDefaults.standard.string(forKey: Self.lastErrorKey)
            )
        }
        let email = KeychainHelper.charger(.gmailEmail) ?? ""
        let masked = Self.masquerEmail(email)
        return GmailStatusResponse(
            connected: true,
            email_masked: masked,
            last_sync: UserDefaults.standard.string(forKey: Self.lastSyncKey),
            found_count: UserDefaults.standard.integer(forKey: Self.foundCountKey),
            error: UserDefaults.standard.string(forKey: Self.lastErrorKey)
        )
    }

    static func masquerEmail(_ addr: String) -> String {
        guard let at = addr.firstIndex(of: "@") else { return "***" }
        let local = String(addr[..<at])
        let dom = String(addr[addr.index(after: at)...])
        guard !local.isEmpty else { return "***@\(dom)" }
        let masked: String
        if local.count <= 2 {
            masked = "\(local.prefix(1))***"
        } else {
            masked = "\(local.prefix(1))***\(local.suffix(1))"
        }
        return "\(masked)@\(dom)"
    }

    // MARK: - Connexion OAuth 2.0 PKCE

    func connecter() async throws -> GmailStatusResponse {
        guard let clientId = clientIdActuel else {
            throw GmailOAuthError.clientIdManquant
        }
        let verifier = Self.genererCodeVerifier()
        let challenge = Self.genererCodeChallenge(verifier)
        let state = Self.genererRandomBase64URL(byteCount: 16)
        let redirect = redirectURI(pour: clientId)

        var comps = URLComponents(string: Self.authEndpoint)!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirect.uri),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scope),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
        ]
        guard let authURL = comps.url else { throw GmailOAuthError.callbackInvalide }

        let callbackURL = try await ouvrirSessionOAuth(url: authURL, callbackScheme: redirect.scheme)
        guard let cbComps = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false) else {
            throw GmailOAuthError.callbackInvalide
        }
        if let err = cbComps.queryItems?.first(where: { $0.name == "error" })?.value {
            if err == "access_denied" { throw GmailOAuthError.annule }
            throw GmailOAuthError.echangeJetonImpossible(err)
        }
        let returnedState = cbComps.queryItems?.first(where: { $0.name == "state" })?.value
        guard returnedState == state,
              let code = cbComps.queryItems?.first(where: { $0.name == "code" })?.value,
              !code.isEmpty else {
            throw GmailOAuthError.callbackInvalide
        }

        let tokens = try await echangerCodeContreJetons(
            code: code,
            clientId: clientId,
            redirectURI: redirect.uri,
            codeVerifier: verifier
        )
        enregistrerJetons(tokens)

        if let email = try? await recupererEmailProfil(accessToken: tokens.access_token) {
            KeychainHelper.sauvegarder(email, pour: .gmailEmail)
        }
        UserDefaults.standard.removeObject(forKey: Self.lastErrorKey)
        return statutLocal()
    }

    func deconnecter() async {
        if let token = KeychainHelper.charger(.gmailRefreshToken) ?? KeychainHelper.charger(.gmailAccessToken),
           var comps = URLComponents(string: Self.revokeEndpoint) {
            comps.queryItems = [URLQueryItem(name: "token", value: token)]
            if let url = comps.url {
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                _ = try? await session.data(for: req)
            }
        }
        KeychainHelper.supprimer(.gmailAccessToken)
        KeychainHelper.supprimer(.gmailRefreshToken)
        KeychainHelper.supprimer(.gmailTokenExpiry)
        KeychainHelper.supprimer(.gmailEmail)
        UserDefaults.standard.removeObject(forKey: Self.lastSyncKey)
        UserDefaults.standard.removeObject(forKey: Self.foundCountKey)
        UserDefaults.standard.removeObject(forKey: Self.lastErrorKey)
    }

    // MARK: - Synchronisation Gmail REST API (lecture seule)

    func analyserMessages(days: Int = 45) async throws -> (parcels: [GmailParcelDTO], scanned: Int) {
        let token = try await obtenirAccessTokenValide()
        let clampedDays = max(1, min(days, 180))
        let query = "newer_than:\(clampedDays)d (colis OR suivi OR livraison OR expedie OR expedition OR tracking OR shipped OR delivery OR parcel OR shipment OR Chronopost OR Colissimo OR Mondial OR Vinted OR Amazon OR DPD OR GLS OR UPS OR FedEx OR DHL OR InPost OR Cainiao OR Relais OR Locker OR bpost OR PostNL OR AliExpress OR Shein OR Temu OR Fnac OR Darty OR Zalando OR Boulanger OR Cdiscount)"

        var listComps = URLComponents(string: "\(Self.gmailAPIBase)/messages")!
        listComps.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "maxResults", value: "80"),
        ]
        guard let listURL = listComps.url else {
            throw GmailOAuthError.apiErreur("URL de recherche invalide.")
        }

        let listData = try await requeteGmail(url: listURL, token: token)
        let listResp = try JSONDecoder().decode(GmailMessageListResponse.self, from: listData)
        let ids = (listResp.messages ?? []).map(\.id)

        var byCode: [String: GmailParcelDTO] = [:]
        var scanned = 0

        for msgId in ids {
            guard let msgURL = URL(string: "\(Self.gmailAPIBase)/messages/\(msgId)?format=full") else { continue }
            guard let msgData = try? await requeteGmail(url: msgURL, token: token),
                  let msg = try? JSONDecoder().decode(GmailFullMessage.self, from: msgData) else {
                continue
            }
            let headers = msg.payload?.headers ?? []
            let sender = headers.first(where: { $0.name.lowercased() == "from" })?.value ?? ""
            let subject = headers.first(where: { $0.name.lowercased() == "subject" })?.value ?? ""
            guard GmailEmailParser.estCandidatTransport(sender: sender, subject: subject) else { continue }

            scanned += 1
            let emailDate: Date
            if let msStr = msg.internalDate, let ms = Double(msStr) {
                emailDate = Date(timeIntervalSince1970: ms / 1000.0)
            } else {
                emailDate = Date()
            }

            var plainParts: [String] = []
            var htmlParts: [String] = []
            if let payload = msg.payload {
                Self.extraireContenuMIME(payload, plain: &plainParts, html: &htmlParts)
            }

            let found = GmailEmailParser.parseMessage(
                sender: sender,
                subject: subject,
                bodyText: plainParts.joined(separator: "\n"),
                htmlBody: htmlParts.joined(separator: "\n"),
                emailDate: emailDate
            )
            for dto in found {
                if let existing = byCode[dto.tracking_number] {
                    byCode[dto.tracking_number] = GmailParcelDTO(
                        tracking_number: existing.tracking_number,
                        carrier: existing.carrier,
                        carrier_name: existing.carrier_name,
                        merchant: existing.merchant,
                        title: existing.title,
                        email_subject: existing.email_subject,
                        email_date: max(existing.email_date, dto.email_date),
                        tracking_url: existing.tracking_url ?? dto.tracking_url,
                        pickup_code: existing.pickup_code ?? dto.pickup_code,
                        pickup_deadline: existing.pickup_deadline ?? dto.pickup_deadline,
                        pickup_location: existing.pickup_location ?? dto.pickup_location,
                        pickup_lat: existing.pickup_lat ?? dto.pickup_lat,
                        pickup_lon: existing.pickup_lon ?? dto.pickup_lon,
                        delivery_window: existing.delivery_window ?? dto.delivery_window,
                        stops_remaining: existing.stops_remaining ?? dto.stops_remaining,
                        live_tracking_url: existing.live_tracking_url ?? dto.live_tracking_url
                    )
                } else {
                    byCode[dto.tracking_number] = dto
                }
            }
        }

        // Géocodage local optionnel des adresses point relais détectées
        var enriched: [GmailParcelDTO] = []
        for dto in byCode.values {
            if let loc = dto.pickup_location, !loc.isEmpty, dto.pickup_lat == nil,
               let coords = await LocalGeocoder.shared.geocode(loc, exact: true) {
                enriched.append(GmailParcelDTO(
                    tracking_number: dto.tracking_number,
                    carrier: dto.carrier,
                    carrier_name: dto.carrier_name,
                    merchant: dto.merchant,
                    title: dto.title,
                    email_subject: dto.email_subject,
                    email_date: dto.email_date,
                    tracking_url: dto.tracking_url,
                    pickup_code: dto.pickup_code,
                    pickup_deadline: dto.pickup_deadline,
                    pickup_location: dto.pickup_location,
                    pickup_lat: coords.lat,
                    pickup_lon: coords.lon,
                    delivery_window: dto.delivery_window,
                    stops_remaining: dto.stops_remaining,
                    live_tracking_url: dto.live_tracking_url
                ))
            } else {
                enriched.append(dto)
            }
        }
        enriched.sort { $0.email_date > $1.email_date }

        let isoFmt = ISO8601DateFormatter()
        isoFmt.formatOptions = [.withInternetDateTime]
        UserDefaults.standard.set(isoFmt.string(from: Date()), forKey: Self.lastSyncKey)
        UserDefaults.standard.set(enriched.count, forKey: Self.foundCountKey)
        UserDefaults.standard.removeObject(forKey: Self.lastErrorKey)

        return (enriched, scanned)
    }

    // MARK: - ASWebAuthenticationSession & Jetons

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            if let win = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
                return win
            }
            if let scene = scenes.first {
                return UIWindow(windowScene: scene)
            }
            return ASPresentationAnchor()
        }
    }

    private func ouvrirSessionOAuth(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            let authSession = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callbackURL, error in
                Task { @MainActor in
                    self.activeAuthSession = nil
                }
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    cont.resume(throwing: GmailOAuthError.annule)
                    return
                }
                if let error {
                    cont.resume(throwing: GmailOAuthError.echangeJetonImpossible(error.localizedDescription))
                    return
                }
                guard let callbackURL else {
                    cont.resume(throwing: GmailOAuthError.callbackInvalide)
                    return
                }
                cont.resume(returning: callbackURL)
            }
            authSession.presentationContextProvider = self
            authSession.prefersEphemeralWebBrowserSession = false
            self.activeAuthSession = authSession
            if !authSession.start() {
                self.activeAuthSession = nil
                cont.resume(throwing: GmailOAuthError.callbackInvalide)
            }
        }
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int?
        let refresh_token: String?
        let token_type: String?
    }

    private func echangerCodeContreJetons(code: String, clientId: String, redirectURI: String, codeVerifier: String) async throws -> TokenResponse {
        guard let url = URL(string: Self.tokenEndpoint) else { throw GmailOAuthError.callbackInvalide }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = [
            "client_id": clientId,
            "code": code,
            "code_verifier": codeVerifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI,
        ]
        req.httpBody = Self.formEncode(body)
        let (data, resp) = try await session.data(for: req)
        let codeStatus = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(codeStatus) else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(codeStatus)"
            throw GmailOAuthError.echangeJetonImpossible(String(msg.prefix(160)))
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    private func obtenirAccessTokenValide() async throws -> String {
        if let access = KeychainHelper.charger(.gmailAccessToken),
           let expStr = KeychainHelper.charger(.gmailTokenExpiry),
           let expTs = Double(expStr),
           Date().timeIntervalSince1970 < expTs - 60 {
            return access
        }
        guard let refresh = KeychainHelper.charger(.gmailRefreshToken),
              let clientId = clientIdActuel,
              let url = URL(string: Self.tokenEndpoint) else {
            throw GmailOAuthError.nonConnecte
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.formEncode([
            "client_id": clientId,
            "refresh_token": refresh,
            "grant_type": "refresh_token",
        ])
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(status)"
            UserDefaults.standard.set("Session Google expirée — reconnecte Gmail.", forKey: Self.lastErrorKey)
            throw GmailOAuthError.echangeJetonImpossible(String(msg.prefix(140)))
        }
        let tokens = try JSONDecoder().decode(TokenResponse.self, from: data)
        enregistrerJetons(tokens)
        return tokens.access_token
    }

    private func enregistrerJetons(_ tokens: TokenResponse) {
        KeychainHelper.sauvegarder(tokens.access_token, pour: .gmailAccessToken)
        if let refresh = tokens.refresh_token, !refresh.isEmpty {
            KeychainHelper.sauvegarder(refresh, pour: .gmailRefreshToken)
        }
        let expiry = Date().timeIntervalSince1970 + Double(tokens.expires_in ?? 3500)
        KeychainHelper.sauvegarder(String(expiry), pour: .gmailTokenExpiry)
    }

    private func recupererEmailProfil(accessToken: String) async throws -> String? {
        guard let url = URL(string: "\(Self.gmailAPIBase)/profile") else { return nil }
        let data = try await requeteGmail(url: url, token: accessToken)
        struct Profile: Decodable { let emailAddress: String? }
        return try JSONDecoder().decode(Profile.self, from: data).emailAddress
    }

    private func requeteGmail(url: URL, token: String) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 {
            throw GmailOAuthError.apiErreur("Session expirée (401) — reconnecte Gmail.")
        }
        guard (200..<300).contains(status) else {
            let txt = String(data: data, encoding: .utf8) ?? "HTTP \(status)"
            throw GmailOAuthError.apiErreur(String(txt.prefix(160)))
        }
        return data
    }

    // MARK: - Décodage Gmail API JSON & MIME

    private struct GmailMessageListResponse: Decodable {
        struct Ref: Decodable { let id: String }
        let messages: [Ref]?
    }

    private struct GmailFullMessage: Decodable {
        let id: String
        let internalDate: String?
        let payload: GmailPayload?
    }

    private struct GmailHeader: Decodable {
        let name: String
        let value: String
    }

    private struct GmailBody: Decodable {
        let data: String?
    }

    private struct GmailPayload: Decodable {
        let mimeType: String?
        let headers: [GmailHeader]?
        let body: GmailBody?
        let parts: [GmailPayload]?
    }

    private static func extraireContenuMIME(_ payload: GmailPayload, plain: inout [String], html: inout [String]) {
        let mime = (payload.mimeType ?? "").lowercased()
        if let encoded = payload.body?.data, !encoded.isEmpty,
           let decoded = decodeBase64URL(encoded) {
            if mime == "text/plain" {
                plain.append(decoded)
            } else if mime == "text/html" {
                html.append(decoded)
            }
        }
        for child in payload.parts ?? [] {
            extraireContenuMIME(child, plain: &plain, html: &html)
        }
    }

    private static func decodeBase64URL(_ input: String) -> String? {
        var b64 = input
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 {
            b64 += String(repeating: "=", count: 4 - rem)
        }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    // MARK: - PKCE & Form encoding

    static func genererCodeVerifier() -> String {
        genererRandomBase64URL(byteCount: 32)
    }

    static func genererCodeChallenge(_ verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncode(Data(digest))
    }

    private static func genererRandomBase64URL(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return base64URLEncode(Data(bytes))
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formEncode(_ dict: [String: String]) -> Data? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=?")
        let str = dict.map { k, v in
            let ek = k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k
            let ev = v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v
            return "\(ek)=\(ev)"
        }.joined(separator: "&")
        return str.data(using: .utf8)
    }
}
