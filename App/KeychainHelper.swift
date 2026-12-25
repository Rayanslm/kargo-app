import Foundation
import Security

enum KeychainHelper {
    static let service = "com.rayanslm.kargo"

    enum Compte: String {
        case bearerToken = "kargo_bearer_token_v1"
        case laposteApiKey = "kargo_laposte_api_key_v1"
        case track17ApiKey = "kargo_track17_api_key_v1"
        case geminiApiKey = "kargo_gemini_api_key_v1"
        case gmailOAuthClientId = "kargo_gmail_oauth_client_id_v1"
        case gmailAccessToken = "kargo_gmail_access_token_v1"
        case gmailRefreshToken = "kargo_gmail_refresh_token_v1"
        case gmailTokenExpiry = "kargo_gmail_token_expiry_v1"
        case gmailEmail = "kargo_gmail_email_v1"
        case gmailIMAPEmail = "kargo_gmail_imap_email_v1"
        case gmailIMAPAppPassword = "kargo_gmail_imap_app_password_v1"
    }

    static func sauvegarder(_ valeur: String, compte: Compte) {
        let propre = valeur.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty, let data = propre.data(using: .utf8) else {
            supprimer(compte: compte)
            return
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: compte.rawValue,
        ]
        SecItemDelete(query as CFDictionary)

        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func charger(compte: Compte) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: compte.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let valeur = String(data: data, encoding: .utf8),
              !valeur.isEmpty else {
            return nil
        }
        return valeur
    }

    static func supprimer(compte: Compte) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: compte.rawValue,
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func sauvegarder(_ valeur: String, pour compte: Compte) {
        sauvegarder(valeur, compte: compte)
    }

    static func charger(_ compte: Compte) -> String? {
        charger(compte: compte)
    }

    static func supprimer(_ compte: Compte) {
        supprimer(compte: compte)
    }

    // --- Rétrocompatibilité Bearer serveur hérité ---

    static func sauvegarderToken(_ token: String) {
        sauvegarder(token, compte: .bearerToken)
    }

    static func chargerToken() -> String? {
        charger(compte: .bearerToken)
    }

    static func supprimerToken() {
        supprimer(compte: .bearerToken)
    }

    static func genererTokenAleatoire() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status == errSecSuccess {
            return bytes.map { String(format: "%02x", $0) }.joined()
        }
        return UUID().uuidString.replacingOccurrences(of: "-", with: "")
            + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16)
    }
}
