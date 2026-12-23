import Foundation
import SwiftUI
import TVServices

struct TVStatusAlert: Identifiable, Hashable, Codable {
    let id: UUID
    let colisId: UUID
    let numeroSuivi: String
    let nomColis: String
    let ancienStatut: StatutColis
    let nouveauStatut: StatutColis
    let lieu: String
    let date: Date
    var lue: Bool = false

    init(
        id: UUID = UUID(),
        colisId: UUID,
        numeroSuivi: String,
        nomColis: String,
        ancienStatut: StatutColis,
        nouveauStatut: StatutColis,
        lieu: String,
        date: Date = Date(),
        lue: Bool = false
    ) {
        self.id = id
        self.colisId = colisId
        self.numeroSuivi = numeroSuivi
        self.nomColis = nomColis
        self.ancienStatut = ancienStatut
        self.nouveauStatut = nouveauStatut
        self.lieu = lieu
        self.date = date
        self.lue = lue
    }

    var titre: String {
        switch nouveauStatut {
        case .outForDelivery: return "En cours de livraison"
        case .delivered: return "Colis livré"
        case .exception: return "Incident de livraison"
        case .inTransit: return "En transit"
        case .shipped: return "Colis expédié"
        case .ordered: return "Commande enregistrée"
        }
    }

    var message: String {
        if lieu.isEmpty {
            return "\(nomColis) — \(nouveauStatut.libelle)"
        }
        return "\(nomColis) · \(lieu)"
    }
}

enum TVScreenRoute: String {
    case accueil
    case detail
    case livres
    case reglages
    case alerte
    case vide
    case jumelage
    case horsligne
}

@MainActor
final class TVStore: ObservableObject {
    @Published var colis: [Colis] = []
    @Published var isLoading: Bool = false
    @Published var isOffline: Bool = false
    @Published var serverConnected: Bool = false
    @Published var needsPairing: Bool = false
    @Published var isDemoMode: Bool = false
    @Published var lastSyncDate: Date? = nil
    @Published var errorMessage: String? = nil

    @Published var activeToast: TVStatusAlert? = nil
    @Published var alertHistory: [TVStatusAlert] = []

    @Published var serverURL: String {
        didSet {
            UserDefaults.standard.set(serverURL, forKey: Self.serverURLKey)
        }
    }
    @Published var hasToken: Bool = false

    // Jumelage sans saisie (deviceSecret reste en mémoire, jamais affiché)
    @Published var pairingId: String? = nil
    @Published var pairingCode: String? = nil
    @Published var pairingExpiresAt: Date? = nil
    @Published var pairingStatusMessage: String? = nil
    @Published var isPairingInProgress: Bool = false
    private var pairingDeviceSecret: String? = nil

    let badgeManager = TVBadgeManager()
    private let client = TVTrackingClient()
    private var pairingTask: Task<Void, Never>? = nil
    private var toastTask: Task<Void, Never>? = nil

    private static let serverURLKey = "kargo_tv_server_url_v1"
    private static let cacheFileName = "kargo_tv_parcels_cache_v1.json"

    init() {
        self.serverURL = UserDefaults.standard.string(forKey: Self.serverURLKey) ?? TVTrackingClient.lanDefaultURL
        self.hasToken = TVKeychainHelper.loadToken() != nil
        loadCache()
    }

    // MARK: - Tri conforme au brief Design UI
    // Ordre : livraison aujourd'hui et point relais, puis alertes (douane d'abord), puis transit par date prévue.

    static func sortActiveForTV(_ items: [Colis], maintenant: Date = Date()) -> [Colis] {
        items.filter { !$0.archive && $0.statut != .delivered }.sorted { a, b in
            let ra = activePriorityRank(a, maintenant: maintenant)
            let rb = activePriorityRank(b, maintenant: maintenant)
            if ra != rb { return ra < rb }
            let da = a.dateLivraisonEstimee ?? Date.distantFuture
            let db = b.dateLivraisonEstimee ?? Date.distantFuture
            if da != db { return da < db }
            return a.derniereMaj > b.derniereMaj
        }
    }

    private static func activePriorityRank(_ c: Colis, maintenant: Date) -> Int {
        let cal = Calendar.current
        let isToday = c.dateLivraisonEstimee.map { cal.isDate($0, inSameDayAs: maintenant) } ?? false
        let isPickup = c.aUnCodeRetrait || (c.noteRelais != nil && c.statut == .outForDelivery)
        if c.statut == .outForDelivery || isToday || isPickup {
            return 0
        }
        if let blocage = TVBlocageColis.detecter(pour: c, maintenant: maintenant) {
            switch blocage {
            case .douane: return 1
            case .sansMouvement: return 2
            }
        }
        if c.statut == .exception { return 2 }
        switch c.statut {
        case .inTransit: return 3
        case .shipped: return 4
        case .ordered: return 5
        case .outForDelivery, .delivered, .exception: return 6
        }
    }

    var activeParcels: [Colis] {
        Self.sortActiveForTV(colis)
    }

    var deliveredParcels: [Colis] {
        colis.filter { !$0.archive && $0.statut == .delivered }
            .sorted { ($0.dateLivraison ?? $0.derniereMaj) > ($1.dateLivraison ?? $1.derniereMaj) }
    }

    var unreadAlertCount: Int {
        alertHistory.filter { !$0.lue }.count
    }

    var badgeTargetCount: Int {
        let outCount = activeParcels.filter { $0.statut == .outForDelivery }.count
        let blocageCount = activeParcels.filter { TVBlocageColis.detecter(pour: $0) != nil }.count
        return max(unreadAlertCount, outCount + blocageCount)
    }

    /// URL QR sans adresse serveur : kargo://pair?id=<id>
    var pairingQRString: String? {
        guard let id = pairingId, !id.isEmpty else { return nil }
        return "kargo://pair?id=\(id)"
    }

    static func formattedHour(_ date: Date?) -> String {
        guard let date else { return "—" }
        let df = DateFormatter()
        df.locale = Locale(identifier: "fr_FR")
        df.dateFormat = "HH:mm"
        return df.string(from: date)
    }

    // MARK: - Détection de changement de statut

    static func detectStatusAlerts(previous: [Colis], updated: [Colis]) -> [TVStatusAlert] {
        let prevByTracking = Dictionary(uniqueKeysWithValues: previous.map { ($0.numeroSuivi.uppercased(), $0) })
        var newAlerts: [TVStatusAlert] = []
        for item in updated where !item.archive {
            let key = item.numeroSuivi.uppercased()
            guard let old = prevByTracking[key] else { continue }
            if old.statut != item.statut {
                newAlerts.append(TVStatusAlert(
                    colisId: item.id,
                    numeroSuivi: item.numeroSuivi,
                    nomColis: item.nom,
                    ancienStatut: old.statut,
                    nouveauStatut: item.statut,
                    lieu: item.lieuActuel
                ))
            }
        }
        return newAlerts
    }

    func showTransientToast(_ alert: TVStatusAlert, durationSeconds: UInt64 = 5) {
        toastTask?.cancel()
        activeToast = alert
        AccessibilityNotification.Announcement("\(alert.titre) : \(alert.message)").post()
        if durationSeconds > 0 {
            toastTask = Task {
                try? await Task.sleep(nanoseconds: durationSeconds * 1_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.3)) {
                    activeToast = nil
                }
            }
        }
    }

    // MARK: - Données d'exemple clairement libellées (simulateur / captures)

    static func exemplesDemoTV() -> [Colis] {
        let now = Date()
        func h(_ hoursAgo: Double) -> Date { now.addingTimeInterval(-hoursAgo * 3600) }
        var base = Colis.exemplesDemo()
        // Ajouter un colis en douane et un colis en point relais avec code retrait pour démonstration complète
        let colisDouane = Colis(
            numeroSuivi: "CY948271635CN",
            nom: "Écouteurs studio sans fil",
            marchand: "Shenzhen Audio",
            transporteurId: "colissimo",
            statut: .inTransit,
            progression: 0.52,
            etaTexte: "Sous 3–5 jours",
            lieuActuel: "Douane Roissy CDG",
            latitude: 49.0097,
            longitude: 2.5479,
            etapes: [
                EtapeColis(date: h(50), titre: "En cours de dédouanement", detail: "Colis retenu en douane import à Roissy.", lieu: "Roissy CDG", statut: .inTransit, latitude: 49.0097, longitude: 2.5479),
                EtapeColis(date: h(96), titre: "Arrivé en France", detail: "Prise en charge plateforme internationale.", lieu: "Roissy", statut: .inTransit)
            ],
            estDemo: true,
            dateLivraisonEstimee: now.addingTimeInterval(4 * 86400)
        )
        let colisRelais = Colis(
            numeroSuivi: "MR883920144FR",
            nom: "Veste imperméable technique",
            marchand: "Decathlon",
            transporteurId: "mondialrelay",
            statut: .outForDelivery,
            progression: 0.92,
            etaTexte: "Aujourd'hui · Point relais",
            lieuActuel: "Relais Librairie du Parc, Lyon",
            latitude: 45.7640,
            longitude: 4.8357,
            etapes: [
                EtapeColis(date: h(2), titre: "Disponible en point relais", detail: "Votre colis vous attend à la Librairie du Parc.", lieu: "Lyon 6e", statut: .outForDelivery, latitude: 45.7640, longitude: 4.8357),
                EtapeColis(date: h(14), titre: "En cours d'acheminement local", detail: "Tournée de distribution régionale.", lieu: "Agence Lyon Est", statut: .inTransit),
                EtapeColis(date: h(36), titre: "Pris en charge par Mondial Relay", detail: "Colis confié au transporteur.", lieu: "Hub Lille", statut: .shipped)
            ],
            estDemo: true,
            codeRetrait: "482916",
            noteRelais: "Librairie du Parc · 14 rue Garibaldi",
            dateLivraisonEstimee: now
        )
        let colisStagnant = Colis(
            numeroSuivi: "DPD772019442",
            nom: "Chargeur GaN 140W USB-C",
            marchand: "Anker",
            transporteurId: "dpd",
            statut: .inTransit,
            progression: 0.44,
            etaTexte: "Vendredi",
            lieuActuel: "Hub Hambourg, Allemagne",
            latitude: 53.5511,
            longitude: 9.9937,
            etapes: [
                EtapeColis(date: h(82), titre: "Tri au centre logistique", detail: "Colis scanné au hub de transit.", lieu: "Hambourg", statut: .inTransit, latitude: 53.5511, longitude: 9.9937),
                EtapeColis(date: h(110), titre: "Expédié par le marchand", detail: "Remis au transporteur DPD.", lieu: "Berlin", statut: .shipped)
            ],
            estDemo: true,
            dateLivraisonEstimee: now.addingTimeInterval(2 * 86400)
        )
        base.insert(colisRelais, at: 0)
        base.append(colisDouane)
        base.append(colisStagnant)
        return base
    }

    func enableDemoMode(withSampleToast: Bool = false) {
        isDemoMode = true
        isOffline = false
        needsPairing = false
        serverConnected = true
        errorMessage = nil
        colis = Self.exemplesDemoTV()
        lastSyncDate = Date()

        if withSampleToast, let first = activeParcels.first {
            let sample = TVStatusAlert(
                colisId: first.id,
                numeroSuivi: first.numeroSuivi,
                nomColis: first.nom,
                ancienStatut: .inTransit,
                nouveauStatut: .outForDelivery,
                lieu: first.lieuActuel
            )
            if !alertHistory.contains(where: { $0.numeroSuivi == sample.numeroSuivi }) {
                alertHistory.insert(sample, at: 0)
            }
            // durationSeconds = 0 en mode capture pour rester visible sur le screenshot
            showTransientToast(sample, durationSeconds: 0)
        } else {
            activeToast = nil
        }
        syncTopShelfAndBadge()
    }

    func enableEmptyMode() {
        isDemoMode = false
        isOffline = false
        needsPairing = false
        serverConnected = true
        errorMessage = nil
        colis = []
        alertHistory = []
        activeToast = nil
        lastSyncDate = Date()
        syncTopShelfAndBadge()
    }

    func enableOfflineDemoMode() {
        isDemoMode = true
        isOffline = true
        needsPairing = false
        serverConnected = false
        colis = Self.exemplesDemoTV()
        lastSyncDate = Date().addingTimeInterval(-900)
        activeToast = nil
    }

    func enablePairingPreviewMode() {
        isDemoMode = true
        needsPairing = true
        pairingId = "demo-tv-01"
        pairingCode = "482 916"
        pairingExpiresAt = Date().addingTimeInterval(300)
        pairingStatusMessage = "En attente d'autorisation depuis votre iPhone…"
    }

    // MARK: - Jumelage sans saisie

    func startPairing() {
        cancelPairing()
        isPairingInProgress = true
        needsPairing = true
        pairingStatusMessage = "Connexion au serveur Kargo…"
        errorMessage = nil

        pairingTask = Task {
            do {
                let start = try await client.startPairing(baseURL: serverURL, deviceName: "Apple TV")
                pairingId = start.id
                pairingCode = Self.formatSixDigitCode(start.code)
                pairingDeviceSecret = start.device_secret
                pairingExpiresAt = Date().addingTimeInterval(TimeInterval(start.expires_in))
                pairingStatusMessage = "En attente d'autorisation sur votre iPhone…"

                let deadline = Date().addingTimeInterval(TimeInterval(start.expires_in))
                while !Task.isCancelled && Date() < deadline {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    guard !Task.isCancelled, let secret = pairingDeviceSecret else { break }
                    let poll = try await client.checkPairingStatus(baseURL: serverURL, id: start.id, deviceSecret: secret)
                    if poll.status == "approved", let tok = poll.token, !tok.isEmpty {
                        TVKeychainHelper.saveToken(tok)
                        hasToken = true
                        needsPairing = false
                        isDemoMode = false
                        clearPairingState()
                        pairingStatusMessage = "Apple TV autorisé en lecture seule."
                        await syncFromServer()
                        return
                    } else if poll.status == "expired" || poll.status == "denied" {
                        break
                    }
                }
                if !Task.isCancelled {
                    clearPairingState()
                    pairingStatusMessage = "Code expiré. Demandez un nouveau code."
                }
            } catch {
                clearPairingState()
                pairingStatusMessage = error.localizedDescription
            }
        }
    }

    func cancelPairing() {
        pairingTask?.cancel()
        pairingTask = nil
        clearPairingState()
    }

    private func clearPairingState() {
        isPairingInProgress = false
        pairingId = nil
        pairingCode = nil
        pairingDeviceSecret = nil
        pairingExpiresAt = nil
    }

    func revokeLocalToken() {
        cancelPairing()
        TVKeychainHelper.deleteToken()
        hasToken = false
        serverConnected = false
        needsPairing = true
    }

    static func formatSixDigitCode(_ raw: String) -> String {
        let digits = raw.filter { $0.isNumber }
        if digits.count == 6 {
            return "\(digits.prefix(3)) \(digits.suffix(3))"
        }
        return raw
    }

    // MARK: - Synchronisation (/sync/parcels) & Actualisation manuelle (/track)

    /// Lecture seule /sync/parcels (appelé à l'ouverture et par le timer 60s détail / 3min accueil).
    func syncFromServer() async {
        if isDemoMode {
            lastSyncDate = Date()
            return
        }
        isLoading = colis.isEmpty
        defer { isLoading = false }

        do {
            let health = try await client.fetchHealth(baseURL: serverURL)
            serverConnected = (health.status == "ok")
            isOffline = false
            let token = TVKeychainHelper.loadToken()
            hasToken = token != nil

            let synced = try await client.fetchSyncedParcels(baseURL: serverURL, token: token)
            needsPairing = false
            errorMessage = nil

            let newAlerts = Self.detectStatusAlerts(previous: colis, updated: synced)
            colis = synced
            lastSyncDate = Date()
            saveCache()

            if let newest = newAlerts.first {
                alertHistory.insert(contentsOf: newAlerts, at: 0)
                if alertHistory.count > 30 { alertHistory = Array(alertHistory.prefix(30)) }
                showTransientToast(newest, durationSeconds: 5)
            }
            syncTopShelfAndBadge()
        } catch TVClientError.unauthorized {
            // Révocation (401) : effacer le jeton et retourner au jumelage
            revokeLocalToken()
            errorMessage = TVClientError.unauthorized.localizedDescription
        } catch {
            serverConnected = false
            isOffline = true
            errorMessage = "Serveur hors ligne"
        }
    }

    /// Appel explicite sur le bouton « Actualiser » : interroge /track/batch (ou /track pour un colis).
    func manualRefreshAll() async {
        if isDemoMode {
            lastSyncDate = Date()
            return
        }
        isLoading = true
        defer { isLoading = false }

        await syncFromServer()
        guard !isOffline && !needsPairing && !colis.isEmpty else { return }

        let token = TVKeychainHelper.loadToken()
        do {
            let batchResults = try await client.trackBatch(baseURL: serverURL, token: token, parcels: colis, force: true)
            let updated = applyTrackResponses(batchResults, to: colis)
            let newAlerts = Self.detectStatusAlerts(previous: colis, updated: updated)
            colis = updated
            lastSyncDate = Date()
            saveCache()
            if let newest = newAlerts.first {
                alertHistory.insert(contentsOf: newAlerts, at: 0)
                showTransientToast(newest, durationSeconds: 5)
            }
            syncTopShelfAndBadge()
        } catch TVClientError.unauthorized {
            revokeLocalToken()
        } catch {
            isOffline = true
        }
    }

    func manualRefreshSingle(id: UUID) async {
        if isDemoMode {
            lastSyncDate = Date()
            return
        }
        guard let target = colis.first(where: { $0.id == id }) else { return }
        let token = TVKeychainHelper.loadToken()
        do {
            let resp = try await client.trackSingle(
                baseURL: serverURL,
                token: token,
                number: target.numeroSuivi,
                carrier: target.transporteurId,
                force: true
            )
            let updated = applyTrackResponses([resp], to: colis)
            let newAlerts = Self.detectStatusAlerts(previous: colis, updated: updated)
            colis = updated
            lastSyncDate = Date()
            isOffline = false
            serverConnected = true
            saveCache()
            if let newest = newAlerts.first {
                alertHistory.insert(contentsOf: newAlerts, at: 0)
                showTransientToast(newest, durationSeconds: 5)
            }
            syncTopShelfAndBadge()
        } catch TVClientError.unauthorized {
            revokeLocalToken()
        } catch {
            isOffline = true
        }
    }

    private func applyTrackResponses(_ responses: [TVServerTrackResponse], to list: [Colis]) -> [Colis] {
        let byNum = Dictionary(uniqueKeysWithValues: responses.map { ($0.tracking_number.uppercased(), $0) })
        return list.map { parcel in
            guard let r = byNum[parcel.numeroSuivi.uppercased()] else { return parcel }
            var copy = parcel
            if let parsed = StatutColis(rawValue: r.status) {
                copy.statut = parsed
            }
            copy.progression = max(0, min(1, r.progress))
            if let eta = r.eta, !eta.isEmpty { copy.etaTexte = eta }
            if !r.current_location.isEmpty { copy.lieuActuel = r.current_location }
            if let lat = r.latitude, let lon = r.longitude {
                copy.latitude = lat
                copy.longitude = lon
            }
            if !r.events.isEmpty {
                copy.etapes = r.events.map { ev in
                    let d = TVTrackingClient.parseISODate(ev.date) ?? Date()
                    let st = StatutColis(rawValue: ev.status) ?? copy.statut
                    return EtapeColis(
                        date: d,
                        titre: ev.title,
                        detail: ev.description,
                        lieu: ev.location,
                        statut: st,
                        latitude: ev.lat,
                        longitude: ev.lon
                    )
                }
            }
            copy.derniereMaj = Date()
            return copy
        }
    }

    // MARK: - Top Shelf (4 prochains colis) & Badge icône

    func syncTopShelfAndBadge() {
        let items = activeParcels.prefix(4).map { c in
            TVTopShelfParcelItem(
                id: c.id.uuidString,
                numeroSuivi: c.numeroSuivi,
                nom: c.nom,
                marchand: c.marchand,
                transporteurNom: c.transporteur.nom,
                statutRaw: c.statut.rawValue,
                statutLibelle: c.statut.libelle,
                etaTexte: c.etaTexte,
                lieuActuel: c.lieuActuel,
                progression: c.progression
            )
        }
        let snapshot = TVTopShelfSnapshot(
            updatedAt: Date(),
            activeCount: activeParcels.count,
            alertCount: unreadAlertCount,
            items: items
        )
        TVTopShelfSnapshot.save(snapshot)
        TVTopShelfContentProvider.topShelfContentDidChange()
        Task {
            await badgeManager.refreshStatus()
            await badgeManager.updateBadge(count: badgeTargetCount)
        }
    }

    // MARK: - Cache dans Caches (purgeable par tvOS)

    private func cacheURL() -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Self.cacheFileName)
    }

    private func saveCache() {
        guard let url = cacheURL() else { return }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(colis) {
            try? data.write(to: url, options: [.atomic])
        }
    }

    private func loadCache() {
        guard let url = cacheURL(),
              let data = try? Data(contentsOf: url),
              let decoded = try? TVTrackingClient.isoDecoder().decode([Colis].self, from: data) else {
            return
        }
        colis = decoded
    }
}
