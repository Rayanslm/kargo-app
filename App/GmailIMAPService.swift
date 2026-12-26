import Foundation
import Network
import UIKit

private enum GmailIMAPLimits {
    static let maxMessageBytes = 12_000_000
    static let maxHeaderBytes = 65_536
    static let maxLiteralBytes = maxMessageBytes + 1
    static let maxResponseMetadataBytes = 1_000_000
    static let maxSearchUIDs = 10_000
}

enum GmailIMAPError: LocalizedError {
    case emailInvalide
    case motDePasseInvalide
    case nonConnecte
    case connexionImpossible(String)
    case authentificationRefusee
    case commandeRejetee(String)
    case reponseInvalide(String)
    case reponseTropVolumineuse(String)
    case delaiDepasse

    var errorDescription: String? {
        switch self {
        case .emailInvalide:
            return "Saisis une adresse Gmail valide (ex. prenom@gmail.com)."
        case .motDePasseInvalide:
            return "Saisis un mot de passe d'application Google valide (16 lettres, avec ou sans espaces)."
        case .nonConnecte:
            return "Connecte d'abord ta boîte Gmail dans Réglages › Gmail."
        case .connexionImpossible(let msg):
            return "Impossible de joindre imap.gmail.com (port 993) : \(msg)"
        case .authentificationRefusee:
            return "Identifiants refusés par Gmail. Vérifie ton adresse et utilise un mot de passe d'application Google de 16 lettres (Validation en deux étapes requise, jamais ton mot de passe principal)."
        case .commandeRejetee(let msg):
            return "Erreur IMAP Gmail : \(msg)"
        case .reponseInvalide(let msg):
            return "Réponse IMAP Gmail invalide : \(msg)"
        case .reponseTropVolumineuse(let msg):
            return "Réponse IMAP Gmail trop volumineuse : \(msg)"
        case .delaiDepasse:
            return "Délai d'attente dépassé lors de la communication avec Gmail."
        }
    }
}

/// Client IMAPS natif pour Gmail (`imap.gmail.com:993` via Apple `Network.framework`, TLS strict).
/// Lecture seule (`EXAMINE` + `BODY.PEEK`) : ne marque jamais tes e-mails comme lus, zéro Google Cloud requis,
/// et aucune expiration à 7 jours.
@MainActor
final class GmailIMAPService {
    static let shared = GmailIMAPService()

    static let host = "imap.gmail.com"
    static let port: UInt16 = 993
    static let appPasswordsURL = URL(string: "https://myaccount.google.com/apppasswords")!

    private static let lastSyncKey = "kargo_gmail_imap_last_sync_v1"
    private static let foundCountKey = "kargo_gmail_imap_found_count_v1"
    private static let lastErrorKey = "kargo_gmail_imap_last_error_v1"
    private static let pendingUIDsKey = "kargo_gmail_imap_pending_uids_v1"
    private static let pendingScopeKey = "kargo_gmail_imap_pending_scope_v1"

    private var sessionGeneration: UInt64 = 0
    private var activeScanTask: Task<(parcels: [GmailParcelDTO], scanned: Int, isComplete: Bool, deferredCount: Int), Error>?

    // MARK: - État & Trousseau iOS (clés additives dédiées, préserve tous les autres tokens)

    var estConnecte: Bool {
        guard let email = KeychainHelper.charger(.gmailIMAPEmail), !email.isEmpty,
              let pass = KeychainHelper.charger(.gmailIMAPAppPassword), !pass.isEmpty else {
            return false
        }
        return true
    }

    var emailActuel: String? {
        KeychainHelper.charger(.gmailIMAPEmail)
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
        let email = KeychainHelper.charger(.gmailIMAPEmail) ?? ""
        return GmailStatusResponse(
            connected: true,
            email_masked: GmailOAuthService.masquerEmail(email),
            last_sync: UserDefaults.standard.string(forKey: Self.lastSyncKey),
            found_count: UserDefaults.standard.integer(forKey: Self.foundCountKey),
            error: UserDefaults.standard.string(forKey: Self.lastErrorKey)
        )
    }

    func deconnecter() {
        sessionGeneration &+= 1
        activeScanTask?.cancel()
        activeScanTask = nil
        KeychainHelper.supprimer(.gmailIMAPEmail)
        KeychainHelper.supprimer(.gmailIMAPAppPassword)
        UserDefaults.standard.removeObject(forKey: Self.lastSyncKey)
        UserDefaults.standard.removeObject(forKey: Self.foundCountKey)
        UserDefaults.standard.removeObject(forKey: Self.lastErrorKey)
        UserDefaults.standard.removeObject(forKey: Self.pendingUIDsKey)
        UserDefaults.standard.removeObject(forKey: Self.pendingScopeKey)
    }

    // MARK: - Validation & utilitaires IMAP (testables unitairement)

    nonisolated static func normaliserEmail(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    nonisolated static func normaliserMotDePasseApplication(_ raw: String) -> String {
        raw.components(separatedBy: .whitespacesAndNewlines)
            .joined()
            .replacingOccurrences(of: "-", with: "")
    }

    nonisolated static func validerIdentifiants(email: String, appPassword: String) throws -> (email: String, password: String) {
        let cleanEmail = normaliserEmail(email)
        guard cleanEmail.contains("@"),
              let at = cleanEmail.firstIndex(of: "@"),
              at != cleanEmail.startIndex,
              cleanEmail[cleanEmail.index(after: at)...].contains("."),
              !cleanEmail.contains("\r"), !cleanEmail.contains("\n") else {
            throw GmailIMAPError.emailInvalide
        }
        let cleanPass = normaliserMotDePasseApplication(appPassword)
        guard cleanPass.count >= 8,
              !cleanPass.contains("\r"), !cleanPass.contains("\n") else {
            throw GmailIMAPError.motDePasseInvalide
        }
        return (cleanEmail, cleanPass)
    }

    nonisolated static func echapperChaineIMAP(_ raw: String) -> String {
        let sansControle = raw
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        let escaped = sansControle
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    nonisolated static func construireDateIMAP(depuis date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "dd-MMM-yyyy"
        return fmt.string(from: date)
    }

    nonisolated static func extraireUIDsRecherche(depuis lignes: [String]) -> [Int] {
        var uids: [Int] = []
        for line in lignes {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.uppercased().hasPrefix("* SEARCH") {
                let reste = trimmed.dropFirst("* SEARCH".count)
                for tok in reste.split(whereSeparator: \.isWhitespace) {
                    if let n = Int(tok) {
                        uids.append(n)
                    }
                }
            }
        }
        return uids
    }

    nonisolated static func extraireUIDsRechercheBorne(depuis lignes: [String]) throws -> [Int] {
        var uids: [Int] = []
        var sawSearchResponse = false
        for line in lignes {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.uppercased().hasPrefix("* SEARCH") else { continue }
            sawSearchResponse = true
            let reste = trimmed.dropFirst("* SEARCH".count)
            for token in reste.split(whereSeparator: \.isWhitespace) {
                guard let uid = Int(token), uid > 0 else {
                    throw GmailIMAPError.reponseInvalide("UID SEARCH contient un identifiant non numérique ; last_sync est conservé.")
                }
                uids.append(uid)
                guard uids.count <= GmailIMAPLimits.maxSearchUIDs else {
                    throw GmailIMAPError.reponseTropVolumineuse("plus de 10 000 UID SEARCH ; last_sync est conservé.")
                }
            }
        }
        guard sawSearchResponse else {
            throw GmailIMAPError.reponseInvalide("réponse UID SEARCH absente ; last_sync est conservé.")
        }
        guard Set(uids).count == uids.count else {
            throw GmailIMAPError.reponseInvalide("UID SEARCH contient des identifiants dupliqués ; last_sync est conservé.")
        }
        return uids
    }

    nonisolated static func tailleMessageIMAPValide(_ size: Int?) -> Bool {
        guard let size, size > 0 else { return false }
        return size <= GmailIMAPLimits.maxMessageBytes
    }

    nonisolated static func enTeteIMAPComplete(_ data: Data) -> Bool {
        guard !data.isEmpty, data.count <= GmailIMAPLimits.maxHeaderBytes else { return false }
        return data.suffix(4).elementsEqual([13, 10, 13, 10]) || data.suffix(2).elementsEqual([10, 10])
    }

    nonisolated static func corpsIMAPComplet(_ data: Data, tailleAttendue: Int) -> Bool {
        guard tailleMessageIMAPValide(tailleAttendue) else { return false }
        return data.count == tailleAttendue && data.count <= GmailIMAPLimits.maxMessageBytes
    }

    nonisolated static func extraireUIDValidity(depuis lignes: [String]) -> Int? {
        for line in lignes {
            guard let range = line.range(of: #"\[UIDVALIDITY\s+(\d+)\]"#, options: .regularExpression) else { continue }
            let token = String(line[range]).replacingOccurrences(of: #"[^0-9]"#, with: "", options: .regularExpression)
            if let value = Int(token), value > 0 { return value }
        }
        return nil
    }

    /// Priorise les UID déjà reportés : ils ne peuvent pas être évincés par de nouveaux messages.
    nonisolated static func repartirUIDsRecherche(
        recherche: [Int],
        enAttente: [Int],
        limite: Int = 80
    ) -> (aTraiter: [Int], aReporter: [Int]) {
        let pending = Array(Set(enAttente.filter { $0 > 0 })).sorted(by: >)
        let pendingSet = Set(pending)
        let fresh = Array(Set(recherche.filter { $0 > 0 && !pendingSet.contains($0) })).sorted(by: >)
        let ordered = pending + fresh
        let boundedLimit = max(1, limite)
        return (Array(ordered.prefix(boundedLimit)), Array(ordered.dropFirst(boundedLimit)))
    }

    // MARK: - Connexion & Scan IMAPS

    func testerEtConnecter(email: String, appPassword: String) async throws -> GmailStatusResponse {
        let creds = try Self.validerIdentifiants(email: email, appPassword: appPassword)
        let gen = sessionGeneration

        try await Task.detached(priority: .userInitiated) {
            let conn = IMAPTLSConnection(host: Self.host, port: Self.port)
            try await conn.connect()
            defer { Task { await conn.disconnect() } }

            try await conn.login(email: creds.email, password: creds.password)
            _ = try await conn.sendCommand("EXAMINE INBOX")
            _ = try? await conn.sendCommand("LOGOUT")
        }.value

        guard sessionGeneration == gen else {
            throw GmailIMAPError.nonConnecte
        }

        KeychainHelper.sauvegarder(creds.email, pour: .gmailIMAPEmail)
        KeychainHelper.sauvegarder(creds.password, pour: .gmailIMAPAppPassword)
        UserDefaults.standard.removeObject(forKey: Self.lastErrorKey)
        return statutLocal()
    }

    func analyserMessages(days: Int = 45) async throws -> (parcels: [GmailParcelDTO], scanned: Int) {
        guard let email = KeychainHelper.charger(.gmailIMAPEmail), !email.isEmpty,
              let password = KeychainHelper.charger(.gmailIMAPAppPassword), !password.isEmpty else {
            throw GmailIMAPError.nonConnecte
        }
        let clampedDays = max(1, min(days, 180))
        let gen = sessionGeneration

        activeScanTask?.cancel()
        let task = Task.detached(priority: .userInitiated) {
            try await Self.executerScanIMAP(email: email, password: password, days: clampedDays)
        }
        activeScanTask = task

        let scanResult: (parcels: [GmailParcelDTO], scanned: Int, isComplete: Bool, deferredCount: Int)
        do {
            scanResult = try await task.value
        } catch {
            if sessionGeneration == gen {
                activeScanTask = nil
                if estConnecte && !(error is CancellationError) {
                    UserDefaults.standard.set(error.localizedDescription, forKey: Self.lastErrorKey)
                }
            }
            throw error
        }
        if sessionGeneration == gen {
            activeScanTask = nil
        }
        guard sessionGeneration == gen, estConnecte else {
            throw GmailIMAPError.nonConnecte
        }

        // Géocodage local optionnel des adresses point relais détectées
        var enriched: [GmailParcelDTO] = []
        for dto in scanResult.parcels {
            guard sessionGeneration == gen, estConnecte else {
                throw GmailIMAPError.nonConnecte
            }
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
                    live_tracking_url: dto.live_tracking_url,
                    pod_photo_url: dto.pod_photo_url,
                    pod_portal_url: dto.pod_portal_url,
                    pod_photo_data_base64: dto.pod_photo_data_base64,
                    pod_caption: dto.pod_caption
                ))
            } else {
                enriched.append(dto)
            }
        }
        enriched.sort { $0.email_date > $1.email_date }

        guard sessionGeneration == gen, estConnecte else {
            throw GmailIMAPError.nonConnecte
        }

        UserDefaults.standard.set(enriched.count, forKey: Self.foundCountKey)
        if scanResult.isComplete {
            let isoFmt = ISO8601DateFormatter()
            isoFmt.formatOptions = [.withInternetDateTime]
            UserDefaults.standard.set(isoFmt.string(from: Date()), forKey: Self.lastSyncKey)
            UserDefaults.standard.removeObject(forKey: Self.lastErrorKey)
        } else {
            UserDefaults.standard.set(
                "Synchronisation incomplète : \(scanResult.deferredCount) e-mail(s) reporté(s). La prochaine synchronisation reprendra automatiquement.",
                forKey: Self.lastErrorKey
            )
        }

        return (enriched, scanResult.scanned)
    }

    private nonisolated static func executerScanIMAP(
        email: String,
        password: String,
        days: Int
    ) async throws -> (parcels: [GmailParcelDTO], scanned: Int, isComplete: Bool, deferredCount: Int) {
        let conn = IMAPTLSConnection(host: Self.host, port: Self.port)
        try await conn.connect()
        defer { Task { await conn.disconnect() } }

        try await conn.login(email: email, password: password)

        // Sélectionne en lecture seule la boîte « Tous les messages » si disponible.
        var selectedMailbox = "INBOX"
        var selectedResponse: IMAPCommandResponse?
        if let listResp = try? await conn.sendCommand("LIST \"\" \"*\"") {
            if let allMailBox = extraireBoiteAllMail(depuis: listResp.untaggedLines),
               let examine = try? await conn.sendCommand("EXAMINE \(echapperChaineIMAP(allMailBox))") {
                selectedMailbox = allMailBox
                selectedResponse = examine
            }
        }
        if selectedResponse == nil {
            selectedResponse = try await conn.sendCommand("EXAMINE INBOX")
        }
        guard let uidValidity = selectedResponse.flatMap({ extraireUIDValidity(depuis: $0.untaggedLines) }) else {
            throw GmailIMAPError.commandeRejetee("Gmail n’a pas fourni UIDVALIDITY ; la file d’attente n’a pas été modifiée.")
        }
        let pendingScope = "\(email.lowercased())|\(selectedMailbox)|\(uidValidity)"
        let defaults = UserDefaults.standard
        let oldScope = defaults.string(forKey: Self.pendingScopeKey)
        let oldPending = oldScope == pendingScope
            ? (defaults.array(forKey: Self.pendingUIDsKey) as? [Int] ?? [])
            : []

        // SEARCH est un instantané complet de la fenêtre ; les UID non traités restent
        // persistés afin que les limites de 80 en-têtes / 45 corps ne perdent aucun e-mail.
        let gmQuery = "newer_than:\(days)d (colis OR suivi OR livraison OR livre OR preuve OR expedie OR expedition OR tracking OR shipped OR delivery OR delivered OR proof OR parcel OR shipment OR Chronopost OR Colissimo OR \"La Poste\" OR laposte OR from:(laposte.fr) OR from:(colissimo.fr) OR Mondial OR Vinted OR Amazon OR DPD OR GLS OR UPS OR FedEx OR DHL OR InPost OR Cainiao OR Relais OR Locker OR bpost OR PostNL OR AliExpress OR Shein OR Temu OR Fnac OR Darty OR Zalando OR Boulanger OR Cdiscount)"
        var searchedUIDs: [Int] = []
        var searchSucceeded = false
        do {
            let rawSearch = try await conn.sendCommand("UID SEARCH X-GM-RAW \(echapperChaineIMAP(gmQuery))")
            searchedUIDs = try extraireUIDsRechercheBorne(depuis: rawSearch.untaggedLines)
            searchSucceeded = true
        } catch let imapErr as GmailIMAPError {
            // Seul un refus IMAP explicite autorise le fallback. Une réponse réseau
            // tronquée ou trop volumineuse rend le flux inutilisable : on interrompt.
            guard case .commandeRejetee = imapErr else { throw imapErr }
        }
        if !searchSucceeded {
            let sinceDate = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
            let sinceStr = construireDateIMAP(depuis: sinceDate)
            let fallbackSearch = try await conn.sendCommand("UID SEARCH SINCE \(sinceStr)")
            searchedUIDs = try extraireUIDsRechercheBorne(depuis: fallbackSearch.untaggedLines)
        }

        let plan = repartirUIDsRecherche(recherche: searchedUIDs, enAttente: oldPending, limite: 80)
        defaults.set(pendingScope, forKey: Self.pendingScopeKey)
        defaults.set(plan.aTraiter + plan.aReporter, forKey: Self.pendingUIDsKey)
        let recentUIDs = plan.aTraiter
        if recentUIDs.isEmpty {
            defaults.set([], forKey: Self.pendingUIDsKey)
            _ = try? await conn.sendCommand("LOGOUT")
            return ([], 0, true, 0)
        }

        let uidSet = recentUIDs.map(String.init).joined(separator: ",")
        let headerLimit = GmailIMAPLimits.maxHeaderBytes
        let headersResp = try await conn.sendCommand(
            "UID FETCH \(uidSet) (UID RFC822.SIZE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)]<0.\(headerLimit)>)"
        )

        // Passe 1 : en-têtes partiels plafonnés à 64 Ko, sans marquer les e-mails comme lus.
        var candidateUIDs: [Int] = []
        var candidateSizes: [Int: Int] = [:]
        var headerUIDsSeen: Set<Int> = []
        var headerRetryUIDs: [Int] = []
        for item in headersResp.fetchItems {
            guard let uid = item.uid else { continue }
            guard recentUIDs.contains(uid), headerUIDsSeen.insert(uid).inserted else {
                throw GmailIMAPError.reponseInvalide("FETCH d’en-têtes avec UID inattendu ou dupliqué ; last_sync est conservé.")
            }
            guard let size = item.rfc822Size, size > 0 else {
                headerRetryUIDs.append(uid)
                continue
            }
            // Les messages dépassant le budget sont volontairement exclus du scan MIME.
            if size > GmailIMAPLimits.maxMessageBytes { continue }
            guard let headerData = item.literals.first,
                  Self.enTeteIMAPComplete(headerData) else {
                headerRetryUIDs.append(uid)
                continue
            }
            let headers = RFC822MIMEParser.parseHeaders(headerData)
            let sender = headers["from"] ?? ""
            let subject = headers["subject"] ?? ""
            if GmailEmailParser.estCandidatTransport(sender: sender, subject: subject) {
                candidateUIDs.append(uid)
                candidateSizes[uid] = size
            }
        }

        var byCode: [String: GmailParcelDTO] = [:]
        var scanned = 0
        var fetchFailures = 0
        var derniereErreurFetch: Error?

        // Passe 2 : téléchargement borné des corps, en conservant chaque UID non traité.
        let bodyUIDs = Array(candidateUIDs.sorted(by: >).prefix(45))
        let bodyUIDSet = Set(bodyUIDs)
        let missingHeaderUIDs = Set(recentUIDs).subtracting(headerUIDsSeen)
        var deferredUIDs = plan.aReporter + Array(missingHeaderUIDs) + headerRetryUIDs
            + candidateUIDs.filter { !bodyUIDSet.contains($0) }

        for uid in bodyUIDs {
            try Task.checkCancellation()
            guard let expectedSize = candidateSizes[uid],
                  Self.tailleMessageIMAPValide(expectedSize) else {
                deferredUIDs.append(uid)
                fetchFailures += 1
                derniereErreurFetch = GmailIMAPError.commandeRejetee("Taille RFC822 absente ou invalide.")
                continue
            }

            do {
                let partialLimit = GmailIMAPLimits.maxMessageBytes + 1
                let msgResp = try await conn.sendCommand(
                    "UID FETCH \(uid) (UID BODY.PEEK[]<0.\(partialLimit)>)"
                )
                guard let fetched = msgResp.fetchItems.first(where: { $0.uid == uid }),
                      let rawData = fetched.literals.first,
                      Self.corpsIMAPComplet(rawData, tailleAttendue: expectedSize) else {
                    deferredUIDs.append(uid)
                    fetchFailures += 1
                    derniereErreurFetch = GmailIMAPError.commandeRejetee("Corps MIME absent, tronqué ou de taille divergente.")
                    continue
                }

                scanned += 1
                let found = parserMessageRFC822(rawData)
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
                            live_tracking_url: existing.live_tracking_url ?? dto.live_tracking_url,
                            pod_photo_url: existing.pod_photo_url ?? dto.pod_photo_url,
                            pod_portal_url: existing.pod_portal_url ?? dto.pod_portal_url,
                            pod_photo_data_base64: existing.pod_photo_data_base64 ?? dto.pod_photo_data_base64,
                            pod_caption: existing.pod_caption ?? dto.pod_caption
                        )
                    } else {
                        byCode[dto.tracking_number] = dto
                    }
                }
            } catch let imapErr as GmailIMAPError {
                switch imapErr {
                case .connexionImpossible, .delaiDepasse, .authentificationRefusee, .reponseTropVolumineuse, .reponseInvalide:
                    throw imapErr
                default:
                    fetchFailures += 1
                    derniereErreurFetch = imapErr
                    deferredUIDs.append(uid)
                }
            }
        }

        // Un résultat partiel garde les UID en attente et ne doit pas avancer last_sync.
        let pendingUIDs = Array(Set(deferredUIDs)).sorted(by: >)
        defaults.set(pendingUIDs, forKey: Self.pendingUIDsKey)
        if scanned == 0 && fetchFailures > 0 {
            throw derniereErreurFetch ?? GmailIMAPError.commandeRejetee("Impossible de télécharger les messages IMAP.")
        }
        _ = try? await conn.sendCommand("LOGOUT")
        return (Array(byCode.values), scanned, pendingUIDs.isEmpty, pendingUIDs.count)
    }

    nonisolated static func extraireBoiteAllMail(depuis lignes: [String]) -> String? {
        for line in lignes {
            let low = line.lowercased()
            guard low.contains("\\all") else { continue }
            // Format IMAP LIST : * LIST (\HasNoChildren \All) "/" "[Gmail]/All Mail"
            if let lastQuote = line.lastIndex(of: "\""),
               let prevQuote = line[..<lastQuote].lastIndex(of: "\"") {
                let name = String(line[line.index(after: prevQuote)..<lastQuote])
                if !name.isEmpty { return name }
            }
        }
        return nil
    }

    // MARK: - Pont RFC822/MIME -> GmailEmailParser (public/internal pour tests unitaires)

    nonisolated static func parserMessageRFC822(_ rawMessageData: Data) -> [GmailParcelDTO] {
        let parsed = RFC822MIMEParser.parseMessage(rawMessageData)
        guard GmailEmailParser.estCandidatTransport(sender: parsed.sender, subject: parsed.subject) else {
            return []
        }

        let found = GmailEmailParser.parseMessage(
            sender: parsed.sender,
            subject: parsed.subject,
            bodyText: parsed.plainText,
            htmlBody: parsed.htmlBody,
            emailDate: parsed.date
        )
        guard !found.isEmpty else { return [] }

        var podAttachmentBase64: String?
        if !parsed.imageAttachments.isEmpty {
            let combinedLow = "\(parsed.subject) \(parsed.plainText)".lowercased()
            let looksDelivered = [
                "livr", "delivered", "preuve", "proof", "photo",
                "boite aux lettres", "boîte aux lettres", "door", "porte",
                "safe place", "remis", "déposé", "depose"
            ].contains { combinedLow.contains($0) }
            let needsAttachment = found.contains {
                ($0.pod_photo_url?.isEmpty ?? true) && ($0.pod_photo_data_base64?.isEmpty ?? true)
            }
            if looksDelivered && needsAttachment {
                podAttachmentBase64 = selectionnerMeilleurePhotoPOD(parsed.imageAttachments)
            }
        }

        guard let podAttachmentBase64 else { return found }
        return found.map { dto in
            GmailParcelDTO(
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
                pickup_lat: dto.pickup_lat,
                pickup_lon: dto.pickup_lon,
                delivery_window: dto.delivery_window,
                stops_remaining: dto.stops_remaining,
                live_tracking_url: dto.live_tracking_url,
                pod_photo_url: dto.pod_photo_url,
                pod_portal_url: dto.pod_portal_url,
                pod_photo_data_base64: dto.pod_photo_data_base64 ?? podAttachmentBase64,
                pod_caption: dto.pod_caption ?? "Photo jointe à l'e-mail transporteur"
            )
        }
    }

    private nonisolated static func selectionnerMeilleurePhotoPOD(_ images: [RFC822MIMEParser.ImageAttachment]) -> String? {
        let blocked = [
            "logo", "icon", "banner", "header", "footer", "social", "facebook",
            "instagram", "twitter", "linkedin", "youtube", "spacer", "pixel",
            "badge", "qrcode", "barcode", "avatar"
        ]
        let scored: [(att: RFC822MIMEParser.ImageAttachment, score: Int)] = images.compactMap { att in
            let low = "\(att.filename.lowercased()) \(att.contentId.lowercased())"
            if blocked.contains(where: { low.contains($0) }) { return nil }
            guard att.data.count >= 2_000, att.data.count <= 12_000_000 else { return nil }
            var score = 0
            if ["pod", "proof", "preuve", "delivery", "livraison", "photo", "door", "safeplace", "parcel", "colis"].contains(where: { low.contains($0) }) {
                score += 5
            }
            if att.mimeType == "image/jpeg" || att.mimeType == "image/jpg" || att.mimeType == "image/heic" {
                score += 2
            }
            if att.data.count >= 15_000 { score += 2 }
            return (att, score)
        }
        .sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.att.data.count > $1.att.data.count
        }

        for candidate in scored.prefix(3) {
            if PreuveDepotStorage.estPhotoLivraisonValide(candidate.att.data) {
                if let img = UIImage(data: candidate.att.data),
                   let jpeg = img.jpegData(compressionQuality: 0.78) {
                    return jpeg.base64EncodedString()
                }
                return candidate.att.data.base64EncodedString()
            }
        }
        return nil
    }
}

// MARK: - Parseur RFC 822 / MIME (100 % autonome, sans dépendance externe)

enum RFC822MIMEParser {
    struct ImageAttachment: Sendable {
        let filename: String
        let contentId: String
        let mimeType: String
        let data: Data
    }

    struct ParsedMessage: Sendable {
        let sender: String
        let subject: String
        let date: Date
        let plainText: String
        let htmlBody: String
        let imageAttachments: [ImageAttachment]
    }

    static func parseMessage(_ rawData: Data) -> ParsedMessage {
        let (headerData, bodyData) = splitHeaderAndBody(rawData)
        let headers = parseHeaders(headerData)
        let sender = headers["from"] ?? ""
        let subject = headers["subject"] ?? ""
        let date = parseRFC2822Date(headers["date"]) ?? Date()

        var plainParts: [String] = []
        var htmlParts: [String] = []
        var images: [ImageAttachment] = []

        extractPart(
            headers: headers,
            body: bodyData,
            plain: &plainParts,
            html: &htmlParts,
            images: &images,
            depth: 0
        )

        return ParsedMessage(
            sender: sender,
            subject: subject,
            date: date,
            plainText: plainParts.joined(separator: "\n"),
            htmlBody: htmlParts.joined(separator: "\n"),
            imageAttachments: images
        )
    }

    static func parseHeaders(_ data: Data) -> [String: String] {
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var unfolded: [String] = []
        for line in normalized.components(separatedBy: "\n") {
            if (line.hasPrefix(" ") || line.hasPrefix("\t")), !unfolded.isEmpty {
                unfolded[unfolded.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
            } else if !line.isEmpty {
                unfolded.append(line)
            }
        }
        var dict: [String: String] = [:]
        for line in unfolded {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
            let rawVal = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            let decoded = decodeRFC2047(rawVal)
            if dict[key] == nil {
                dict[key] = decoded
            }
        }
        return dict
    }

    static func decodeRFC2047(_ input: String) -> String {
        guard input.contains("=?") else { return input }
        // Supprime les espaces blancs entre deux mots encodés adjacents (RFC 2047 §6.2)
        let collapsed: String
        if let adjRx = try? NSRegularExpression(pattern: #"\?=\s+=\?"#) {
            collapsed = adjRx.stringByReplacingMatches(
                in: input,
                range: NSRange(input.startIndex..., in: input),
                withTemplate: "?==?"
            )
        } else {
            collapsed = input
        }
        guard let rx = try? NSRegularExpression(pattern: #"=\?([^?]+)\?([bBqQ])\?([^?]*)\?="#) else {
            return collapsed
        }
        let ns = collapsed as NSString
        let matches = rx.matches(in: collapsed, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return collapsed }

        var result = ""
        var cursor = 0
        for m in matches {
            if m.range.location > cursor {
                result += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            }
            let charset = ns.substring(with: m.range(at: 1)).lowercased()
            let encoding = ns.substring(with: m.range(at: 2)).uppercased()
            let payload = ns.substring(with: m.range(at: 3))

            let decodedData: Data?
            if encoding == "B" {
                decodedData = Data(base64Encoded: payload, options: .ignoreUnknownCharacters)
            } else {
                let withSpaces = payload.replacingOccurrences(of: "_", with: " ")
                decodedData = decodeQuotedPrintableData(withSpaces)
            }
            if let data = decodedData, let str = decodeString(data, charset: charset) {
                result += str
            } else {
                result += ns.substring(with: m.range)
            }
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length {
            result += ns.substring(from: cursor)
        }
        return result
    }

    static func decodeQuotedPrintableData(_ input: String) -> Data {
        let bytes = Array(input.utf8)
        var out = Data()
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x3D { // '='
                if i + 2 < bytes.count && bytes[i + 1] == 0x0D && bytes[i + 2] == 0x0A {
                    i += 3
                    continue
                }
                if i + 1 < bytes.count && bytes[i + 1] == 0x0A {
                    i += 2
                    continue
                }
                if i + 2 < bytes.count,
                   let hi = hexVal(bytes[i + 1]),
                   let lo = hexVal(bytes[i + 2]) {
                    out.append((hi << 4) | lo)
                    i += 3
                    continue
                }
            }
            out.append(b)
            i += 1
        }
        return out
    }

    private static func hexVal(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30
        case 0x41...0x46: return byte - 0x41 + 10
        case 0x61...0x66: return byte - 0x61 + 10
        default: return nil
        }
    }

    private static func extractPart(
        headers: [String: String],
        body: Data,
        plain: inout [String],
        html: inout [String],
        images: inout [ImageAttachment],
        depth: Int
    ) {
        guard depth < 8 else { return }
        let ctRaw = headers["content-type"] ?? "text/plain; charset=utf-8"
        let mimeType = ctRaw.split(separator: ";").first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? "text/plain"

        if mimeType.hasPrefix("multipart/"), let boundary = extractParameter("boundary", from: ctRaw) {
            let parts = splitMultipart(body, boundary: boundary)
            for partData in parts {
                let (ph, pb) = splitHeaderAndBody(partData)
                let partHeaders = parseHeaders(ph)
                extractPart(headers: partHeaders, body: pb, plain: &plain, html: &html, images: &images, depth: depth + 1)
            }
            return
        }

        let transferEncoding = (headers["content-transfer-encoding"] ?? "7bit")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let decodedBody = decodeBodyData(body, transferEncoding: transferEncoding)
        let charset = extractParameter("charset", from: ctRaw) ?? "utf-8"

        if mimeType == "text/plain" {
            if let str = decodeString(decodedBody, charset: charset), !str.isEmpty {
                plain.append(str)
            }
        } else if mimeType == "text/html" {
            if let str = decodeString(decodedBody, charset: charset), !str.isEmpty {
                html.append(str)
            }
        } else if ["image/jpeg", "image/jpg", "image/png", "image/webp", "image/heic"].contains(mimeType) {
            let disp = headers["content-disposition"] ?? ""
            let filename = extractParameter("filename", from: disp)
                ?? extractParameter("name", from: ctRaw)
                ?? ""
            let cid = (headers["content-id"] ?? "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "<> \t\r\n"))
            images.append(ImageAttachment(
                filename: decodeRFC2047(filename),
                contentId: cid,
                mimeType: mimeType,
                data: decodedBody
            ))
        }
    }

    private static func decodeBodyData(_ body: Data, transferEncoding: String) -> Data {
        switch transferEncoding {
        case "base64":
            if let str = String(data: body, encoding: .ascii) ?? String(data: body, encoding: .utf8),
               let decoded = Data(base64Encoded: str, options: .ignoreUnknownCharacters) {
                return decoded
            }
            return body
        case "quoted-printable":
            let str = String(data: body, encoding: .isoLatin1) ?? ""
            return decodeQuotedPrintableData(str)
        default:
            return body
        }
    }

    private static func splitHeaderAndBody(_ data: Data) -> (Data, Data) {
        let crlfcrlf = Data([0x0D, 0x0A, 0x0D, 0x0A])
        if let range = data.range(of: crlfcrlf) {
            return (data.subdata(in: data.startIndex..<range.lowerBound), data.subdata(in: range.upperBound..<data.endIndex))
        }
        let lflf = Data([0x0A, 0x0A])
        if let range = data.range(of: lflf) {
            return (data.subdata(in: data.startIndex..<range.lowerBound), data.subdata(in: range.upperBound..<data.endIndex))
        }
        return (data, Data())
    }

    private static func splitMultipart(_ body: Data, boundary: String) -> [Data] {
        guard let marker = "--\(boundary)".data(using: .utf8), !marker.isEmpty else { return [] }
        var parts: [Data] = []
        var searchStart = body.startIndex
        var previousPartStart: Data.Index?

        while searchStart < body.endIndex,
              let range = body.range(of: marker, in: searchStart..<body.endIndex) {
            if let start = previousPartStart, start < range.lowerBound {
                var end = range.lowerBound
                if end >= body.index(start, offsetBy: 2, limitedBy: body.endIndex) ?? body.endIndex,
                   body[body.index(before: end)] == 0x0A {
                    end = body.index(before: end)
                    if end > start && body[body.index(before: end)] == 0x0D {
                        end = body.index(before: end)
                    }
                }
                if start < end {
                    parts.append(body.subdata(in: start..<end))
                }
            }

            let after = range.upperBound
            if after + 2 <= body.endIndex && body[after] == 0x2D && body[after + 1] == 0x2D {
                // "--boundary--" fin du multipart
                break
            }
            var nextStart = after
            if nextStart < body.endIndex && body[nextStart] == 0x0D { nextStart += 1 }
            if nextStart < body.endIndex && body[nextStart] == 0x0A { nextStart += 1 }
            previousPartStart = nextStart
            searchStart = nextStart
        }
        return parts
    }

    private static func extractParameter(_ name: String, from header: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        guard let rx = try? NSRegularExpression(
            pattern: "(?i)(?:^|[;\\s])\(escaped)\\s*=\\s*(?:\"([^\"]+)\"|([^;\\s]+))"
        ) else { return nil }
        let nsRange = NSRange(header.startIndex..., in: header)
        guard let m = rx.firstMatch(in: header, range: nsRange) else { return nil }
        if m.range(at: 1).location != NSNotFound, let r = Range(m.range(at: 1), in: header) {
            return String(header[r])
        }
        if m.range(at: 2).location != NSNotFound, let r = Range(m.range(at: 2), in: header) {
            return String(header[r])
        }
        return nil
    }

    private static func decodeString(_ data: Data, charset: String) -> String? {
        switch charset.lowercased() {
        case "utf-8", "utf8":
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        case "iso-8859-1", "latin1", "iso8859-1":
            return String(data: data, encoding: .isoLatin1) ?? String(data: data, encoding: .utf8)
        case "windows-1252", "cp1252":
            return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .utf8)
        default:
            return String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1)
                ?? String(data: data, encoding: .windowsCP1252)
        }
    }

    static func parseRFC2822Date(_ raw: String?) -> Date? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else {
            return nil
        }
        // Supprime les commentaires finaux de type "(UTC)" ou "(CEST)"
        if let paren = s.range(of: #"\s*\([^)]*\)\s*$"#, options: .regularExpression) {
            s.removeSubrange(paren)
        }
        let formats = [
            "EEE, d MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "d MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm Z",
            "EEE, d MMM yyyy HH:mm:ss zzz",
        ]
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        for f in formats {
            fmt.dateFormat = f
            if let d = fmt.date(from: s) {
                return d
            }
        }
        return nil
    }
}

// MARK: - Transport IMAPS TLS sur Apple Network.framework

private struct IMAPFetchItem: Sendable {
    var uid: Int?
    var rfc822Size: Int?
    var literals: [Data] = []
}

private struct IMAPCommandResponse: Sendable {
    let status: String // "OK", "NO", "BAD"
    let message: String
    let untaggedLines: [String]
    let fetchItems: [IMAPFetchItem]
}

private actor IMAPTLSConnection {
    private let host: String
    private let port: UInt16
    private let queue = DispatchQueue(label: "com.rayanslm.kargo.imap.tls")
    private var connection: NWConnection?
    private var buffer = Data()
    private var tagCounter = 0

    init(host: String, port: UInt16) {
        self.host = host
        self.port = port
    }

    func connect() async throws {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw GmailIMAPError.connexionImpossible("Port invalide")
        }
        let tlsOptions = NWProtocolTLS.Options()
        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.connectionTimeout = 15
        let params = NWParameters(tls: tlsOptions, tcp: tcpOptions)

        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)
        self.connection = conn

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let stateBox = ReadyContinuationBox(continuation: cont)
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    stateBox.resumeSuccess()
                case .failed(let err):
                    stateBox.resumeFailure(GmailIMAPError.connexionImpossible(err.localizedDescription))
                case .waiting:
                    // État transitoire réseau (changement Wi-Fi/5G, négociation VPN/DNS) : on laisse le délai de 15 s décider.
                    break
                case .cancelled:
                    stateBox.resumeFailure(GmailIMAPError.connexionImpossible("Connexion interrompue"))
                default:
                    break
                }
            }
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 15) {
                if !stateBox.estResolue {
                    conn.cancel()
                }
                stateBox.resumeFailure(GmailIMAPError.delaiDepasse)
            }
        }

        // Lit la bannière initiale `* OK Gimap ready...`
        let greeting = try await readLine()
        guard greeting.uppercased().hasPrefix("* OK") || greeting.uppercased().hasPrefix("* PREAUTH") else {
            throw GmailIMAPError.connexionImpossible(greeting)
        }
    }

    func disconnect() {
        connection?.cancel()
        connection = nil
        buffer.removeAll(keepingCapacity: false)
    }

    func login(email: String, password: String) async throws {
        let cmd = "LOGIN \(GmailIMAPService.echapperChaineIMAP(email)) \(GmailIMAPService.echapperChaineIMAP(password))"
        let resp = try await sendCommand(cmd, allowFailure: true)
        if resp.status != "OK" {
            let low = resp.message.lowercased()
            if resp.status == "NO" || low.contains("auth") || low.contains("credential") || low.contains("password") || low.contains("web login") {
                throw GmailIMAPError.authentificationRefusee
            }
            throw GmailIMAPError.commandeRejetee(resp.message)
        }
    }

    func sendCommand(_ command: String, allowFailure: Bool = false) async throws -> IMAPCommandResponse {
        tagCounter += 1
        let tag = String(format: "K%04d", tagCounter)
        try await writeAll(Data("\(tag) \(command)\r\n".utf8))

        var untaggedLines: [String] = []
        var fetchItems: [IMAPFetchItem] = []
        var untaggedMetadataBytes = 0

        while true {
            let line = try await readLine()

            if line.hasPrefix("\(tag) ") {
                let reste = String(line.dropFirst(tag.count + 1))
                let parts = reste.split(separator: " ", maxSplits: 1)
                let status = parts.first.map(String.init)?.uppercased() ?? "BAD"
                let message = parts.count > 1 ? String(parts[1]) : ""
                let resp = IMAPCommandResponse(
                    status: status,
                    message: message,
                    untaggedLines: untaggedLines,
                    fetchItems: fetchItems
                )
                if !allowFailure && status != "OK" {
                    throw GmailIMAPError.commandeRejetee(message.isEmpty ? status : message)
                }
                return resp
            }

            if line.hasPrefix("* "), line.uppercased().contains(" FETCH ") {
                untaggedMetadataBytes += line.utf8.count
                guard untaggedMetadataBytes <= GmailIMAPLimits.maxResponseMetadataBytes else {
                    throw GmailIMAPError.reponseTropVolumineuse("métadonnées FETCH au-delà du budget ; last_sync est conservé.")
                }
                var item = parseFetchMetadata(line)
                var currentLine = line
                while let literalSize = try trailingLiteralSize(currentLine) {
                    let literalData = try await readExact(literalSize)
                    item.literals.append(literalData)
                    currentLine = try await readLine()
                    mergeFetchMetadata(currentLine, into: &item)
                }
                fetchItems.append(item)
            } else {
                // Les réponses de recherche peuvent tenir sur une seule ligne énorme : plafonne les métadonnées.
                untaggedMetadataBytes += line.utf8.count
                guard untaggedMetadataBytes <= GmailIMAPLimits.maxResponseMetadataBytes else {
                    throw GmailIMAPError.reponseTropVolumineuse("métadonnées de réponse au-delà du budget ; last_sync est conservé.")
                }
                // Gère aussi d'éventuels littéraux sur d'autres réponses untagged
                var currentLine = line
                untaggedLines.append(currentLine)
                while let literalSize = try trailingLiteralSize(currentLine) {
                    _ = try await readExact(literalSize)
                    currentLine = try await readLine()
                    untaggedLines.append(currentLine)
                }
            }
        }
    }

    private func trailingLiteralSize(_ line: String) throws -> Int? {
        guard line.hasSuffix("}"), let open = line.lastIndex(of: "{") else { return nil }
        let numStr = String(line[line.index(after: open)..<line.index(before: line.endIndex)])
        guard let n = Int(numStr), n >= 0 else {
            throw GmailIMAPError.reponseInvalide("taille de littéral IMAP invalide.")
        }
        guard n <= GmailIMAPLimits.maxLiteralBytes else {
            throw GmailIMAPError.reponseTropVolumineuse("littéral supérieur au plafond de sécurité.")
        }
        return n
    }

    private func parseFetchMetadata(_ line: String) -> IMAPFetchItem {
        var item = IMAPFetchItem()
        mergeFetchMetadata(line, into: &item)
        return item
    }

    private func mergeFetchMetadata(_ line: String, into item: inout IMAPFetchItem) {
        if item.uid == nil,
           let rx = try? NSRegularExpression(pattern: #"\bUID\s+(\d+)"#, options: .caseInsensitive),
           let m = rx.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let r = Range(m.range(at: 1), in: line),
           let uid = Int(line[r]) {
            item.uid = uid
        }
        if item.rfc822Size == nil,
           let rx = try? NSRegularExpression(pattern: #"\bRFC822\.SIZE\s+(\d+)"#, options: .caseInsensitive),
           let m = rx.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let r = Range(m.range(at: 1), in: line),
           let size = Int(line[r]) {
            item.rfc822Size = size
        }
    }

    private func writeAll(_ data: Data) async throws {
        guard let conn = connection else {
            throw GmailIMAPError.connexionImpossible("Session fermée")
        }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            conn.send(content: data, completion: .contentProcessed { error in
                if let error {
                    cont.resume(throwing: GmailIMAPError.connexionImpossible(error.localizedDescription))
                } else {
                    cont.resume(returning: ())
                }
            })
        }
    }

    private func readLine() async throws -> String {
        let crlf = Data([0x0D, 0x0A])
        while true {
            if buffer.count > GmailIMAPLimits.maxResponseMetadataBytes {
                throw GmailIMAPError.reponseTropVolumineuse("ligne de réponse au-delà du budget.")
            }
            if let range = buffer.range(of: crlf) {
                let lineData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
                buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                return String(data: lineData, encoding: .utf8)
                    ?? String(data: lineData, encoding: .isoLatin1)
                    ?? ""
            }
            if let lf = buffer.firstIndex(of: 0x0A) {
                let lineData = buffer.subdata(in: buffer.startIndex..<lf)
                buffer.removeSubrange(buffer.startIndex...lf)
                return String(data: lineData, encoding: .utf8)
                    ?? String(data: lineData, encoding: .isoLatin1)
                    ?? ""
            }
            try await fillBuffer()
        }
    }

    private func readExact(_ count: Int) async throws -> Data {
        while buffer.count < count {
            try await fillBuffer()
        }
        let end = buffer.index(buffer.startIndex, offsetBy: count)
        let chunk = buffer.subdata(in: buffer.startIndex..<end)
        buffer.removeSubrange(buffer.startIndex..<end)
        return chunk
    }

    private func fillBuffer() async throws {
        guard let conn = connection else {
            throw GmailIMAPError.connexionImpossible("Connexion fermée")
        }
        let chunk: Data = try await withCheckedThrowingContinuation { cont in
            let box = DataContinuationBox(continuation: cont)
            conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { content, _, isComplete, error in
                if let error {
                    box.resumeFailure(GmailIMAPError.connexionImpossible(error.localizedDescription))
                    return
                }
                if let content, !content.isEmpty {
                    box.resumeSuccess(content)
                    return
                }
                if isComplete {
                    box.resumeFailure(GmailIMAPError.connexionImpossible("Connexion fermée par Gmail"))
                    return
                }
                box.resumeFailure(GmailIMAPError.delaiDepasse)
            }
            queue.asyncAfter(deadline: .now() + 25) {
                box.resumeFailure(GmailIMAPError.delaiDepasse)
            }
        }
        buffer.append(chunk)
    }
}

private final class ReadyContinuationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?

    init(continuation: CheckedContinuation<Void, Error>) {
        self.continuation = continuation
    }

    var estResolue: Bool {
        lock.lock()
        let resolved = (continuation == nil)
        lock.unlock()
        return resolved
    }

    func resumeSuccess() {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(returning: ())
    }

    func resumeFailure(_ error: Error) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(throwing: error)
    }
}

private final class DataContinuationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data, Error>?

    init(continuation: CheckedContinuation<Data, Error>) {
        self.continuation = continuation
    }

    func resumeSuccess(_ data: Data) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(returning: data)
    }

    func resumeFailure(_ error: Error) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(throwing: error)
    }
}
