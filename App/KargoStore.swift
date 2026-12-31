import Foundation
import Observation
import WidgetKit
import CoreLocation
import MapKit

@MainActor
@Observable
final class KargoStore {
    static let shared = KargoStore()

    var colis: [Colis] = []
    var serveurPersonnelActive = UserDefaults.standard.bool(forKey: "kargo_legacy_server_enabled_v2") {
        didSet { UserDefaults.standard.set(serveurPersonnelActive, forKey: "kargo_legacy_server_enabled_v2") }
    }
    var serveurURL: String = UserDefaults.standard.string(forKey: TrackingClient.serverURLKey) ?? TrackingClient.defaultServerURL {
        didSet {
            UserDefaults.standard.set(serveurURL, forKey: TrackingClient.serverURLKey)
        }
    }
    var urlServeurActive: String?
    var enChargement = false
    var enSyncGmail = false
    var enSyncMultiAppareils = false
    var enSyncCloudKit = false
    var cloudSyncActive: Bool = CloudSyncService.estActiveParUtilisateur {
        didSet { CloudSyncService.estActiveParUtilisateur = cloudSyncActive }
    }
    var derniereSynchroCloudKit: Date? = UserDefaults.standard.object(forKey: CloudSyncService.lastSyncKey) as? Date
    var clesRevision = 0
    var serveurEnLigne: Bool?
    var latenceServeurMs: Int?
    var routeServeurActive: String?
    var versionServeur: String?
    var nbTransporteursServeur: Int?
    var derniereVerificationServeur: Date?
    var authProtected = false
    var authErreur = false
    var apiKeysStatus = ServerAPIKeysStatus(laposte_configured: false, track17_configured: false)
    var watcherStatus: ServerWatcherStatus?
    var gmailStatus: GmailStatusResponse = GmailStatusResponse(connected: false, email_masked: nil, last_sync: nil, found_count: 0, error: nil)
    var derniereSynchroMultiAppareils: Date?
    var bandeau: String?
    var colisSelectionnePourDetail: UUID?
    var colisSelectionnePourGuichet: UUID?
    var dernierScanGmailCount = 0
    var emailImportCandidats: [GmailParcelDTO] = []
    var emailImportScannedCount = 0
    var afficherApercuImportEmail = false
    var preuvesRevision = 0
    var pendingUploadCount = 0
    var pendingDeleteCount = 0
    var dernierePurgePreuves: Date? = UserDefaults.standard.object(forKey: "kargo_derniere_purge_preuves") as? Date
    var dernierNombrePurges: Int? = UserDefaults.standard.object(forKey: "kargo_dernier_nb_purges") as? Int
    var nbPreuvesServeur: Int? = UserDefaults.standard.object(forKey: "kargo_nb_preuves_serveur") as? Int
    var enRelancepreuves = false

    private let client = TrackingClient()
    private var preuvesEnTelechargement: Set<String> = []
    private var repriseFilePreuvesEnCours = false
    private var sauvegardeDebouncedTask: Task<Void, Never>?
    private var widgetReloadDebouncedTask: Task<Void, Never>?
    private var bandeauTask: Task<Void, Never>?
    private var storeCorrompu = false
    private let fileURL: URL
    private let tombstonesURL: URL
    private var tombstones: [String: String] = [:]
    private var lastAutoSyncAt: Date?
    private var lastAutoGmailSyncAt: Date?
    private let estModeTest: Bool

    init(pourTests: Bool = false) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.fileURL = docs.appendingPathComponent("kargo_colis_v1.json")
        self.tombstonesURL = docs.appendingPathComponent("kargo_tombstones_v1.json")
        let etatVidePourCapture = ProcessInfo.processInfo.arguments.contains("--etat-vide")
        let estModeUITest = KargoRuntime.estModeUITest && !etatVidePourCapture
        self.estModeTest = pourTests || etatVidePourCapture || KargoRuntime.estModeUITest
        // Les tests UI utilisent un jeu de données déterministe et isolé.
        // Ils ne lisent/écrivent jamais les colis personnels ni les services système.
        if estModeUITest {
            self.colis = Self.donneesFictivesPourUITests()
        }
        // Les tests et captures d'état vide ne doivent pas toucher au disque,
        // au géocodeur, aux preuves, widgets, notifications ou synchronisations.
        guard !self.estModeTest else { return }
        chargerTombstones()
        charger()
        rafraichirEtatLocal()
        // Ne jamais injecter de faux colis dans une installation réelle.
        // Nettoyer aussi les anciennes données de démonstration déjà persistées,
        // sans toucher aux colis réels de l'utilisateur.
        if colis.contains(where: \.estDemo) {
            supprimerDemos(silencieux: true)
        }
        synchroniserWidget(reloadImmediat: true)
    }

    /// Trois colis fictifs réservés aux tests UI. Jamais chargés ni sauvegardés en production.
    private static func donneesFictivesPourUITests() -> [Colis] {
        let maintenant = Date()
        func creer(
            numero: String,
            nom: String,
            marchand: String,
            transporteur: String,
            statut: StatutColis,
            progression: Double,
            jourETA: Int,
            latitude: Double,
            longitude: Double
        ) -> Colis {
            let dateEvenement = maintenant.addingTimeInterval(-3_600)
            let lieu = "Centre de tri"
            return Colis(
                numeroSuivi: numero,
                nom: nom,
                marchand: marchand,
                transporteurId: transporteur,
                statut: statut,
                progression: progression,
                etaTexte: "Dans \(jourETA) jour(s)",
                lieuActuel: lieu,
                latitude: latitude,
                longitude: longitude,
                etapes: [
                    EtapeColis(
                        date: dateEvenement,
                        titre: statut.libelle,
                        detail: "Événement de démonstration généré pour les tests automatisés.",
                        lieu: lieu,
                        statut: statut,
                        latitude: latitude,
                        longitude: longitude
                    )
                ],
                estDemo: true,
                dateAjout: maintenant.addingTimeInterval(-86_400),
                derniereMaj: maintenant.addingTimeInterval(-Double(jourETA) * 60)
            )
        }

        return [
            creer(
                numero: "6A12345678901",
                nom: "Commande de test — Colissimo",
                marchand: "Boutique Kargo",
                transporteur: "colissimo",
                statut: .inTransit,
                progression: 0.58,
                jourETA: 1,
                latitude: 49.519,
                longitude: 5.761
            ),
            creer(
                numero: "XT123456789FR",
                nom: "Commande de test — Chronopost",
                marchand: "Boutique Kargo",
                transporteur: "chronopost",
                statut: .shipped,
                progression: 0.32,
                jourETA: 2,
                latitude: 49.120,
                longitude: 6.176
            ),
            creer(
                numero: "MR12345678",
                nom: "Commande de test — Mondial Relay",
                marchand: "Boutique Kargo",
                transporteur: "mondialrelay",
                statut: .ordered,
                progression: 0.14,
                jourETA: 3,
                latitude: 48.8566,
                longitude: 2.3522
            )
        ]
    }

    func rafraichirEtatLocal() {
        apiKeysStatus = ServerAPIKeysStatus(
            laposte_configured: aCleLaPoste,
            track17_configured: aCle17Track
        )
        if GmailIMAPService.shared.estConnecte {
            gmailStatus = GmailIMAPService.shared.statutLocal()
        } else if !serveurPersonnelActive || GmailOAuthService.shared.estConnecte {
            gmailStatus = GmailOAuthService.shared.statutLocal()
        }
        clesRevision += 1
    }

    var modeAutonome: Bool { !serveurPersonnelActive }

    var couvertureLocale: (total: Int, directsPublics: Int, apiOfficielle: Int, universel17Track: Int) {
        DirectTrackingEngine.couvertureCatalogue()
    }

    var aCleLaPoste: Bool {
        _ = clesRevision
        return !(KeychainHelper.charger(.laposteApiKey)?.isEmpty ?? true)
    }

    var aCle17Track: Bool {
        _ = clesRevision
        return !(KeychainHelper.charger(.track17ApiKey)?.isEmpty ?? true)
    }

    var aCleGemini: Bool {
        _ = clesRevision
        return !(KeychainHelper.charger(.geminiApiKey)?.isEmpty ?? true)
    }

    var aClientIdGmailOAuth: Bool {
        _ = clesRevision
        return GmailOAuthService.shared.estConfigure
    }

    var gmailConnecteIMAP: Bool {
        _ = clesRevision
        return GmailIMAPService.shared.estConnecte
    }

    var gmailConnecteOAuth: Bool {
        _ = clesRevision
        return GmailOAuthService.shared.estConnecte
    }

    var gmailConnecteLocal: Bool {
        _ = clesRevision
        return GmailIMAPService.shared.estConnecte || GmailOAuthService.shared.estConnecte
    }

    var gmailConnecte: Bool {
        gmailConnecteLocal || (serveurPersonnelActive && gmailStatus.connected)
    }

    var gmailModeConnexionLibelle: String {
        if gmailConnecteIMAP { return "Gmail direct (IMAP)" }
        if gmailConnecteOAuth { return "Gmail OAuth" }
        if serveurPersonnelActive && gmailStatus.connected { return "Gmail (serveur)" }
        return "Non connecté"
    }

    var colisNonArchives: [Colis] {
        colis.filter { !$0.archive }
    }

    var colisActifs: [Colis] {
        colis.filter { $0.estActif }.sorted { $0.derniereMaj > $1.derniereMaj }
    }

    var colisLivres: [Colis] {
        colis.filter { !$0.archive && $0.statutEffectif == .delivered }.sorted { $0.derniereMaj > $1.derniereMaj }
    }

    var colisArchives: [Colis] {
        colis.filter { $0.archive }.sorted { $0.derniereMaj > $1.derniereMaj }
    }

    var nbEnLivraison: Int {
        colisActifs.filter { $0.statutEffectif == .outForDelivery }.count
    }

    var nbEnTransit: Int {
        colisActifs.filter { $0.statutEffectif == .inTransit || $0.statutEffectif == .shipped || $0.statutEffectif == .ordered }.count
    }

    var nbIncidents: Int {
        colisActifs.filter { $0.statutEffectif == .exception }.count
    }

    var aDesDemos: Bool {
        colis.contains { $0.estDemo }
    }

    var nomConnexionServeur: String {
        guard let active = urlServeurActive else { return "mini-PC" }
        if active.contains("192.168.") { return "LAN" }
        if active.contains("100.") { return "Tailscale" }
        return "mini-PC"
    }

    var aUnTokenLocal: Bool {
        !(KeychainHelper.chargerToken()?.isEmpty ?? true)
    }

    func afficherBandeau(_ msg: String, duree: TimeInterval = 3.5) {
        bandeauTask?.cancel()
        bandeau = msg
        bandeauTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duree))
            guard let self, !Task.isCancelled else { return }
            if self.bandeau == msg {
                self.bandeau = nil
            }
        }
    }

    func effacerBandeau() {
        bandeauTask?.cancel()
        bandeauTask = nil
        bandeau = nil
    }

    func charger() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else {
            storeCorrompu = false
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode([Colis].self, from: data)
            colis = decoded
            storeCorrompu = false
        } catch {
            // Anti-wipe : sauvegarde une copie .corrupt et refuse d'écraser le fichier existant par les démos
            let ts = Int(Date().timeIntervalSince1970)
            let backupURL = fileURL.deletingLastPathComponent().appendingPathComponent("kargo_colis_v1.json.corrupt.\(ts)")
            try? fm.copyItem(at: fileURL, to: backupURL)
            storeCorrompu = true
            afficherBandeau("Sauvegarde locale corrompue — copie conservée.")
        }
    }

    func sauvegarder() {
        guard !estModeTest, !storeCorrompu else { return }
        sauvegardeDebouncedTask?.cancel()
        sauvegardeDebouncedTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled else { return }
            self.ecrireDisqueMaintenant()
        }
    }

    func flusherSauvegarde() {
        guard !estModeTest else { return }
        sauvegardeDebouncedTask?.cancel()
        sauvegardeDebouncedTask = nil
        guard !storeCorrompu else { return }
        ecrireDisqueMaintenant(reloadWidgetImmediat: true)
    }

    private func ecrireDisqueMaintenant(reloadWidgetImmediat: Bool = false) {
        if let data = try? JSONEncoder().encode(colis) {
            try? data.write(to: fileURL, options: .atomic)
        }
        HistoriquePredictionsIA.mesurerLivraisons(colis)
        synchroniserWidget(reloadImmediat: reloadWidgetImmediat)
    }

    private func chargerTombstones() {
        guard let data = try? Data(contentsOf: tombstonesURL),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return
        }
        tombstones = decoded
    }

    private func sauvegarderTombstones() {
        if let data = try? JSONEncoder().encode(tombstones) {
            try? data.write(to: tombstonesURL, options: .atomic)
        }
    }

    private func enregistrerTombstone(_ id: UUID) {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        tombstones[id.uuidString.uppercased()] = fmt.string(from: Date())
        sauvegarderTombstones()
    }

    func synchroniserWidget(reloadImmediat: Bool = false) {
        guard !estModeTest else { return }
        let suivisIA = HistoriquePredictionsIA.suivis()
        let items = colisActifs.prefix(5).map { c in
            let ia = suivisIA[c.id.uuidString]
            return WidgetColisItem(
                id: c.id.uuidString,
                nom: c.nom,
                transporteur: c.transporteur.nom,
                symbole: c.transporteur.symbole,
                statutRaw: c.statutEffectif.rawValue,
                statutLibelle: c.statutEffectif.libelle,
                progression: c.progression,
                lieu: c.lieuExactAffiche,
                eta: c.estDisponibleRetrait ? "À retirer" : (c.etaTexte ?? ""),
                codeRetrait: c.codeRetrait,
                relaisLatitude: (c.coordonneePointRelais ?? c.coordonneeActuelle)?.latitude,
                relaisLongitude: (c.coordonneePointRelais ?? c.coordonneeActuelle)?.longitude,
                relaisAdresse: c.noteRelais,
                etaIA: c.affichePredictionLivraison ? ia?.dernierLibelle : nil,
                etaIAISO: c.affichePredictionLivraison ? ia?.derniereISO : nil,
                confianceIA: c.affichePredictionLivraison ? ia?.confiance : nil,
                dateLimiteRetrait: c.dateLimiteRetrait,
                dernierEvenement: c.dernierEvenement?.titre
            )
        }
        let colisAvecCodePrioritaire = colisActifs
            .filter { !($0.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
            .sorted { a, b in
                let dateA = a.dateLimiteRetrait ?? .distantFuture
                let dateB = b.dateLimiteRetrait ?? .distantFuture
                if dateA != dateB { return dateA < dateB }
                let prioA = (a.estEnPointRelais || a.statutEffectif == .outForDelivery) ? 0 : 1
                let prioB = (b.estEnPointRelais || b.statutEffectif == .outForDelivery) ? 0 : 1
                if prioA != prioB { return prioA < prioB }
                return a.derniereMaj > b.derniereMaj
            }.first
        let codeRetraitPrioritaire = colisAvecCodePrioritaire.map { c in
            WidgetColisItem(
                id: c.id.uuidString,
                nom: c.nom,
                transporteur: c.transporteur.nom,
                symbole: c.transporteur.symbole,
                statutRaw: c.statutEffectif.rawValue,
                statutLibelle: c.statutEffectif.libelle,
                progression: c.progression,
                lieu: c.lieuExactAffiche,
                eta: c.etaTexte ?? "",
                codeRetrait: c.codeRetrait,
                relaisLatitude: c.coordonneePointRelais?.latitude,
                relaisLongitude: c.coordonneePointRelais?.longitude,
                relaisAdresse: c.noteRelais,
                dateLimiteRetrait: c.dateLimiteRetrait
            )
        }
        let urgentRetract = colis
            .filter { !$0.archive && $0.estDansFenetreRetractation && ($0.joursRestantsRetractation ?? 99) < 3 }
            .min { ($0.dateLimiteRetractation ?? .distantFuture) < ($1.dateLimiteRetractation ?? .distantFuture) }
        let snap = WidgetSnapshot(
            misAJour: Date(),
            nbActifs: colisActifs.count,
            nbEnLivraison: nbEnLivraison,
            nbLivres: colisLivres.count,
            items: Array(items),
            retractationNom: urgentRetract?.nom,
            retractationLimite: urgentRetract?.dateLimiteRetractation,
            masquerPinVerrouille: KargoReglagesPartages.masquerPinVerrouille,
            codeRetraitPrioritaire: codeRetraitPrioritaire
        )
        WidgetSnapshot.sauvegarder(snap)
        KargoWatchConnectivityManager.shared.synchroniser(snap)
        if reloadImmediat {
            widgetReloadDebouncedTask?.cancel()
            widgetReloadDebouncedTask = nil
            WidgetCenter.shared.reloadAllTimelines()
        } else {
            widgetReloadDebouncedTask?.cancel()
            widgetReloadDebouncedTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    // --- Santé, Auth, Clés API, Watcher ---

    func verifierServeur(synchroAuto: Bool = false) async {
        guard serveurPersonnelActive else {
            serveurEnLigne = false
            urlServeurActive = nil
            latenceServeurMs = nil
            routeServeurActive = nil
            derniereVerificationServeur = Date()
            return
        }
        do {
            let res = try await client.health(baseURL: serveurURL)
            serveurEnLigne = true
            urlServeurActive = res.usedBaseURL
            latenceServeurMs = res.latenceMs
            routeServeurActive = res.route
            versionServeur = res.health.version
            nbTransporteursServeur = res.health.carriers
            derniereVerificationServeur = Date()
            authProtected = res.health.protected ?? false
            authErreur = false

            do {
                let st = try await client.gmailStatus(baseURL: res.usedBaseURL)
                gmailStatus = st.status
            } catch TrackingClientError.unauthorized {
                authErreur = true
                return
            } catch {}

            if let keys = try? await client.keysStatus(baseURL: res.usedBaseURL) {
                apiKeysStatus = keys.status
            }
            if let ws = try? await client.watcherStatus(baseURL: res.usedBaseURL) {
                watcherStatus = ws.status
            }
            if synchroAuto {
                await synchroniserMultiAppareils(silencieux: true)
            }
        } catch {
            serveurEnLigne = false
            urlServeurActive = nil
            latenceServeurMs = nil
            routeServeurActive = nil
            derniereVerificationServeur = Date()
        }
    }

    func activerProtectionServeur(tokenManuel: String? = nil) async throws {
        guard serveurPersonnelActive else { throw TrackingClientError.serverError("Active temporairement le serveur personnel dans Réglages pour utiliser cette fonction héritée.") }
        let token = (tokenManuel?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? KeychainHelper.genererTokenAleatoire()
        let currentToken = KeychainHelper.chargerToken()
        let action = authProtected ? "rotate" : "enable"
        let res = try await client.configureAuth(baseURL: urlServeurActive ?? serveurURL, action: action, token: token, currentToken: currentToken)
        KeychainHelper.sauvegarderToken(token)
        authProtected = res.status.protected
        authErreur = false
        urlServeurActive = res.usedBaseURL
        KargoHaptics.success()
        afficherBandeau(action == "rotate" ? "Jeton Bearer renouvelé et enregistré." : "Serveur protégé par jeton Bearer !")
        await verifierServeur()
    }

    func appairerTokenExistant(_ token: String) async throws {
        guard serveurPersonnelActive else { throw TrackingClientError.serverError("Le serveur personnel est désactivé en mode local.") }
        let propre = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard propre.count >= 16 else {
            throw TrackingClientError.serverError("Le jeton doit contenir au moins 16 caractères.")
        }
        KeychainHelper.sauvegarderToken(propre)
        authErreur = false
        await verifierServeur(synchroAuto: true)
        if authErreur {
            KargoHaptics.error()
            throw TrackingClientError.unauthorized
        }
        KargoHaptics.success()
        afficherBandeau("Appareil appairé au serveur Kargo !")
    }

    func desactiverProtectionServeur() async throws {
        guard serveurPersonnelActive else { throw TrackingClientError.serverError("Le serveur personnel est désactivé en mode local.") }
        let res = try await client.configureAuth(baseURL: urlServeurActive ?? serveurURL, action: "disable", token: nil, currentToken: KeychainHelper.chargerToken())
        KeychainHelper.supprimerToken()
        authProtected = res.status.protected
        authErreur = false
        urlServeurActive = res.usedBaseURL
        KargoHaptics.success()
        afficherBandeau("Protection Bearer désactivée.")
    }

    func enregistrerClesAPI(laposteKey: String?, track17Key: String?) async throws {
        guard serveurPersonnelActive else { throw TrackingClientError.serverError("Les clés API du serveur sont indisponibles en mode local.") }
        let res = try await client.setAPIKeys(baseURL: urlServeurActive ?? serveurURL, laposteKey: laposteKey, track17Key: track17Key)
        apiKeysStatus = res.status
        urlServeurActive = res.usedBaseURL
        KargoHaptics.success()
        afficherBandeau("Clés API enregistrées (chiffrées sur mini-PC).")
    }

    func enregistrerClesLocales(
        laposteKey: String? = nil,
        track17Key: String? = nil,
        geminiKey: String? = nil,
        gmailClientId: String? = nil
    ) {
        var modifications = 0
        if let k = laposteKey {
            let p = k.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.isEmpty { KeychainHelper.supprimer(.laposteApiKey) } else { KeychainHelper.sauvegarder(p, compte: .laposteApiKey) }
            modifications += 1
        }
        if let k = track17Key {
            let p = k.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.isEmpty { KeychainHelper.supprimer(.track17ApiKey) } else { KeychainHelper.sauvegarder(p, compte: .track17ApiKey) }
            modifications += 1
        }
        if let k = geminiKey {
            let p = k.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.isEmpty { KeychainHelper.supprimer(.geminiApiKey) } else { KeychainHelper.sauvegarder(p, compte: .geminiApiKey) }
            modifications += 1
        }
        if let cid = gmailClientId {
            GmailOAuthService.shared.sauvegarderClientId(cid)
            modifications += 1
        }
        rafraichirEtatLocal()
        if modifications > 0 {
            KargoHaptics.success()
            afficherBandeau("Clés locales enregistrées dans le Trousseau iOS.")
        }
    }

    func enregistrerConfigWatcher(enabled: Bool, ntfyURL: String, webhookURL: String, checkGmail: Bool, checkParcels: Bool) async throws {
        guard serveurPersonnelActive else { throw TrackingClientError.serverError("La surveillance du mini-PC est désactivée en mode local.") }
        let res = try await client.configureWatcher(
            baseURL: urlServeurActive ?? serveurURL,
            enabled: enabled,
            ntfyURL: ntfyURL,
            webhookURL: webhookURL,
            checkGmail: checkGmail,
            checkParcels: checkParcels
        )
        watcherStatus = res.status
        urlServeurActive = res.usedBaseURL
        KargoHaptics.success()
        afficherBandeau(enabled ? "Surveillance 15 min activée !" : "Configuration enregistrée.")
    }

    func lancerWatcherMaintenant() async throws -> ServerWatcherRunResult {
        guard serveurPersonnelActive else { throw TrackingClientError.serverError("La surveillance du mini-PC est désactivée en mode local.") }
        let res = try await client.runWatcherNow(baseURL: urlServeurActive ?? serveurURL)
        urlServeurActive = res.usedBaseURL
        if let ws = try? await client.watcherStatus(baseURL: res.usedBaseURL) {
            watcherStatus = ws.status
        }
        KargoHaptics.success()
        return res.result
    }

    // --- Synchro multi-appareils iPhone <-> iPad ---

    func synchroniserMultiAppareils(silencieux: Bool = false) async {
        guard serveurPersonnelActive, !enSyncMultiAppareils else { return }
        enSyncMultiAppareils = true
        defer { enSyncMultiAppareils = false }

        let base = urlServeurActive ?? serveurURL
        // On ne synchronise pas les colis de démonstration sur le serveur partagé
        let debutSync = Date()
        let reelsLocaux = colis.filter { !$0.estDemo }
        let idsAvantSync = Set(reelsLocaux.map { $0.id.uuidString.uppercased() })
        do {
            let res = try await client.syncParcels(baseURL: base, parcels: reelsLocaux, deletedIds: tombstones)
            urlServeurActive = res.usedBaseURL
            serveurEnLigne = true
            authErreur = false
            lastAutoSyncAt = Date()
            derniereSynchroMultiAppareils = Date()
            appliquerStatutPreuves(res.sync.proofs)
            Task { await self.rejouerFileAttentePreuves() }

            // Fusionne les tombstones (serveur + éventuels nouveaux tombstones créés pendant l'await)
            var mergedTombstones = res.sync.deleted_ids
            let isoFmt = ISO8601DateFormatter()
            isoFmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            for (k, v) in tombstones {
                let uk = k.uppercased()
                if let exist = mergedTombstones[uk] {
                    if TrackingClient.parseDate(v) >= TrackingClient.parseDate(exist) {
                        mergedTombstones[uk] = v
                    }
                } else {
                    mergedTombstones[uk] = v
                }
            }
            tombstones = mergedTombstones
            sauvegarderTombstones()

            // Re-fusionne l'état serveur avec les modifications/ajouts locaux survenus pendant l'await réseau
            var parId: [String: Colis] = [:]
            for s in res.sync.parcels {
                let uid = s.id.uuidString.uppercased()
                if let delTs = mergedTombstones[uid], TrackingClient.parseDate(delTs) >= s.derniereMaj {
                    continue
                }
                parId[uid] = s
            }
            for local in colis {
                let uid = local.id.uuidString.uppercased()
                if local.estDemo {
                    if parId[uid] == nil { parId[uid] = local }
                    continue
                }
                if let delTs = mergedTombstones[uid], TrackingClient.parseDate(delTs) >= local.derniereMaj {
                    continue
                }
                let estNouveauPendantAwait = !idsAvantSync.contains(uid)
                let modifiePendantAwait = local.derniereMaj >= debutSync
                if let serveur = parId[uid] {
                    if local.derniereMaj > serveur.derniereMaj || modifiePendantAwait {
                        parId[uid] = local
                    }
                } else if estNouveauPendantAwait || modifiePendantAwait {
                    parId[uid] = local
                }
            }
            let merged = Array(parId.values).sorted { $0.derniereMaj > $1.derniereMaj }

            if !merged.isEmpty || !reelsLocaux.isEmpty {
                colis = merged
                sauvegarder()
            }
            let preuvesManquantes = merged
                .filter { !$0.estDemo }
                .compactMap(\.preuveDepotFichier)
                .filter { !$0.isEmpty && !PreuveDepotStorage.existe(nomFichier: $0) }
            if !preuvesManquantes.isEmpty {
                Task {
                    for nom in preuvesManquantes {
                        await self.assurerPreuveLocale(pour: nom)
                    }
                }
            }
            if !silencieux {
                KargoHaptics.success()
                afficherBandeau("Synchro réussie (\(res.sync.parcels.count) colis partagé(s)).")
            }
        } catch TrackingClientError.unauthorized {
            authErreur = true
            if !silencieux {
                KargoHaptics.error()
                afficherBandeau("Jeton Bearer requis pour la synchronisation.")
            }
        } catch {
            if !silencieux {
                afficherBandeau("Synchronisation multi-appareils indisponible.")
            }
        }
    }

    func synchroSiNecessaire() async {
        if cloudSyncActive && CloudSyncService.cloudKitDisponibleDansBuild {
            if lastAutoSyncAt == nil || Date().timeIntervalSince(lastAutoSyncAt!) >= 45 {
                await synchroniserCloudKit(silencieux: true)
            }
        }
        guard serveurPersonnelActive else { return }
        if let last = lastAutoSyncAt, Date().timeIntervalSince(last) < 20 {
            return
        }
        await synchroniserMultiAppareils(silencieux: true)
    }

    func synchroniserCloudKit(silencieux: Bool = false) async {
        guard !enSyncCloudKit else { return }
        guard CloudSyncService.cloudKitDisponibleDansBuild else {
            if !silencieux {
                afficherBandeau("CloudKit nécessite un build signé avec identifiant développeur Apple — utilise l'export portable.")
            }
            return
        }
        enSyncCloudKit = true
        defer { enSyncCloudKit = false }
        do {
            let result = try await CloudSyncService.shared.synchroniserAvecCloudKit(
                colisLocaux: colis,
                tombstonesLocaux: tombstones
            )
            tombstones = result.tombstones
            sauvegarderTombstones()
            colis = result.parcels
            flusherSauvegarde()
            lastAutoSyncAt = Date()
            derniereSynchroCloudKit = Date()
            if !silencieux {
                KargoHaptics.success()
                afficherBandeau("iCloud synchronisé (\(result.parcels.count) colis).")
            }
        } catch {
            if !silencieux {
                KargoHaptics.error()
                afficherBandeau(error.localizedDescription)
            }
        }
    }

    func synchroniserCloudKitSiActive(silencieux: Bool = true) async {
        guard cloudSyncActive, CloudSyncService.cloudKitDisponibleDansBuild else { return }
        await synchroniserCloudKit(silencieux: silencieux)
    }

    // --- Export / Import JSON ---

    func exporterColisJSON() throws -> Data {
        try CloudSyncService.creerSauvegardePortable(colis: colis, tombstones: tombstones, inclurePreuves: true)
    }

    func importerColisJSON(_ data: Data) throws -> Int {
        let decoded = try CloudSyncService.decoderSauvegardePortable(data)
        var ajoutes = 0
        var maj = 0
        for (k, v) in decoded.tombstones {
            let uk = k.uppercased()
            if let exist = tombstones[uk] {
                if TrackingClient.parseDate(v) > TrackingClient.parseDate(exist) {
                    tombstones[uk] = v
                }
            } else {
                tombstones[uk] = v
            }
        }
        sauvegarderTombstones()

        for item in decoded.parcels {
            if let idx = colis.firstIndex(where: { $0.id == item.id || $0.numeroSuivi == item.numeroSuivi }) {
                if item.derniereMaj > colis[idx].derniereMaj {
                    colis[idx] = item
                    maj += 1
                }
            } else {
                colis.insert(item, at: 0)
                ajoutes += 1
            }
        }
        var preuvesRestaurees = 0
        for (nomFichier, b64) in decoded.proofsBase64 {
            if let raw = Data(base64Encoded: b64),
               PreuveDepotStorage.enregistrerData(raw, nomFichier: nomFichier) {
                preuvesRestaurees += 1
            }
        }
        if preuvesRestaurees > 0 {
            preuvesRevision += 1
        }
        flusherSauvegarde()
        KargoHaptics.success()
        Task {
            await synchroniserCloudKitSiActive(silencieux: true)
            await synchroniserMultiAppareils(silencieux: true)
        }
        return ajoutes + maj
    }

    // --- Géocodage exact d'un point relais ---

    func geocoderLieuExact(_ place: String) async -> (lat: Double, lon: Double)? {
        let propre = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard propre.count >= 4 else { return nil }

        // 1) Serveur personnel hérité si explicitement activé.
        if serveurPersonnelActive, let res = try? await client.geocode(baseURL: urlServeurActive ?? serveurURL, place: propre, exact: true) {
            urlServeurActive = res.usedBaseURL
            serveurEnLigne = true
            return (res.coords.lat, res.coords.lon)
        }

        // 2) Géocodeur local autonome (62 hubs + Apple MapKit + Nominatim + cache).
        return await LocalGeocoder.shared.geocode(propre, exact: true)
    }

    // --- Gestion colis ---

    enum ResultatAjoutColis: Equatable {
        case ajoute
        case doublon(nom: String)
        case invalide
    }

    @discardableResult
    func ajouterColis(
        numeroRaw: String,
        nom: String,
        marchand: String,
        transporteurId: String,
        estRetour: Bool = false,
        colisOrigineId: UUID? = nil
    ) async -> ResultatAjoutColis {
        let numero = Transporteur.normaliser(numeroRaw)
        guard numero.count >= 6 else { return .invalide }

        if let existant = colis.first(where: { $0.numeroSuivi == numero }) {
            KargoHaptics.warning()
            afficherBandeau("Ce colis est déjà suivi.")
            return .doublon(nom: existant.nom)
        }

        let tr = transporteurId == "auto" ? Transporteur.detecter(numero) : Transporteur.trouver(transporteurId)
        let nouveau = Colis(
            numeroSuivi: numero,
            nom: nom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Colis \(tr.nom)" : nom.trimmingCharacters(in: .whitespacesAndNewlines),
            marchand: marchand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? tr.nom : marchand.trimmingCharacters(in: .whitespacesAndNewlines),
            transporteurId: tr.id,
            statut: .ordered,
            progression: 0.14,
            etaTexte: nil,
            lieuActuel: "",
            latitude: nil,
            longitude: nil,
            etapes: [
                EtapeColis(date: Date(), titre: "Colis ajouté à Kargo", detail: "Suivi initialisé auprès de \(tr.nom).", lieu: "", statut: .ordered)
            ],
            urlSuivi: tr.url(pour: numero)?.absoluteString,
            sourceEmail: false,
            estDemo: false,
            estRetour: estRetour,
            colisOrigineId: estRetour ? colisOrigineId : nil
        )
        colis.insert(nouveau, at: 0)
        flusherSauvegarde()
        KargoHaptics.success()
        afficherBandeau("Colis ajouté · actualisation en direct…")
        await rafraichir(colisId: nouveau.id, force: true)
        await synchroniserCloudKitSiActive(silencieux: true)
        await synchroniserMultiAppareils(silencieux: true)
        return .ajoute
    }

    func rafraichirTout(silencieux: Bool = false) async {
        enChargement = true
        defer { enChargement = false }

        let cibles = colisActifs.filter { !$0.estDemo }

        if !serveurPersonnelActive {
            guard !cibles.isEmpty else {
                await synchroniserCloudKitSiActive(silencieux: true)
                if !silencieux {
                    afficherBandeau(colis.isEmpty ? "Aucun colis à actualiser." : "Colis à jour en mode autonome.")
                }
                return
            }

            let ids = cibles.map(\.id)
            let resultats = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
                for id in ids {
                    group.addTask { await self.rafraichir(colisId: id, force: true) }
                }
                var acc: [Bool] = []
                for await ok in group { acc.append(ok) }
                return acc
            }
            let majOk = resultats.filter { $0 }.count
            let horsDirect = resultats.filter { !$0 }.count

            // Géocodage des adresses point relais manquantes en local
            for c in colisActifs where !c.estDemo {
                if let note = c.noteRelais, !note.isEmpty, c.pickupLat == nil || c.pickupLon == nil {
                    if let coords = await geocoderLieuExact(note),
                       let idx = colis.firstIndex(where: { $0.id == c.id }) {
                        colis[idx].pickupLat = coords.lat
                        colis[idx].pickupLon = coords.lon
                        sauvegarder()
                    }
                }
            }

            await synchroniserCloudKitSiActive(silencieux: true)
            await LiveActivityManager.shared.synchroniserAutoActivation(colis: colis)

            if !silencieux {
                if majOk > 0 && horsDirect == 0 {
                    KargoHaptics.success()
                    afficherBandeau("\(majOk) colis actualisé\(majOk > 1 ? "s" : "") en direct.")
                } else if majOk > 0 && horsDirect > 0 {
                    KargoHaptics.success()
                    afficherBandeau("\(majOk) actualisé\(majOk > 1 ? "s" : ""), \(horsDirect) via portail officiel.")
                } else {
                    afficherBandeau("Suivi direct indisponible — ouvre le portail ou ajoute une clé 17TRACK.")
                }
            }
            return
        }

        await verifierServeur()

        guard !cibles.isEmpty else {
            await synchroniserMultiAppareils(silencieux: true)
            if !silencieux {
                if serveurEnLigne != true { afficherBandeau("Hors ligne — données locales.") }
            }
            return
        }

        var majOk = 0
        var echecs = 0

        if serveurEnLigne == true {
            do {
                let items = cibles.map { (number: $0.numeroSuivi, carrierId: $0.transporteurId) }
                var parNumero: [String: ServerTrackResponse] = [:]
                var activeBase = urlServeurActive ?? serveurURL
                // Le serveur limite /track/batch à 30 colis par requête : on découpe en tranches de 30.
                for start in stride(from: 0, to: items.count, by: 30) {
                    let end = min(start + 30, items.count)
                    let chunk = Array(items[start..<end])
                    let batch = try await client.trackBatch(baseURL: activeBase, items: chunk, force: true)
                    activeBase = batch.usedBaseURL
                    for r in batch.results {
                        parNumero[Transporteur.normaliser(r.tracking_number)] = r
                    }
                }
                urlServeurActive = activeBase
                serveurEnLigne = true
                for cible in cibles {
                    if let res = parNumero[Transporteur.normaliser(cible.numeroSuivi)] {
                        await appliquerReponseServeur(res, colisId: cible.id)
                        majOk += 1
                    } else {
                        echecs += 1
                    }
                }
            } catch TrackingClientError.unauthorized {
                authErreur = true
                if !silencieux {
                    KargoHaptics.error()
                    afficherBandeau("Jeton Bearer requis — vérifie Réglages › Sécurité.")
                }
                return
            } catch {
                serveurEnLigne = false
                let ids = cibles.map { $0.id }
                let resultats = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
                    for id in ids {
                        group.addTask { await self.rafraichir(colisId: id, force: true) }
                    }
                    var acc: [Bool] = []
                    for await ok in group { acc.append(ok) }
                    return acc
                }
                majOk = resultats.filter { $0 }.count
                echecs = resultats.filter { !$0 }.count
            }
        } else {
            let ids = cibles.map { $0.id }
            let resultats = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
                for id in ids {
                    group.addTask { await self.rafraichir(colisId: id, force: true) }
                }
                var acc: [Bool] = []
                for await ok in group { acc.append(ok) }
                return acc
            }
            majOk = resultats.filter { $0 }.count
            echecs = resultats.filter { !$0 }.count
        }

        // Si un colis possède une adresse de point relais mais pas encore de coordonnées exactes, on géocode
        for c in colisActifs where !c.estDemo {
            if let note = c.noteRelais, !note.isEmpty, c.pickupLat == nil || c.pickupLon == nil {
                if let coords = await geocoderLieuExact(note),
                   let idx = colis.firstIndex(where: { $0.id == c.id }) {
                    colis[idx].pickupLat = coords.lat
                    colis[idx].pickupLon = coords.lon
                    sauvegarder()
                }
            }
        }

        await synchroniserMultiAppareils(silencieux: true)
        await LiveActivityManager.shared.synchroniserAutoActivation(colis: colis)

        if !silencieux {
            if majOk > 0 && echecs == 0 {
                KargoHaptics.success()
                afficherBandeau("\(majOk) colis actualisé(s).")
            } else if majOk > 0 && echecs > 0 {
                afficherBandeau("\(majOk) actualisé(s), \(echecs) hors ligne.")
            } else {
                KargoHaptics.error()
                afficherBandeau("Actualisation impossible — vérifie Tailscale ou le Wi-Fi.")
            }
        }
    }

    private func appliquerReponseServeur(_ res: ServerTrackResponse, colisId: UUID) async {
        guard let i = colis.firstIndex(where: { $0.id == colisId }) else { return }
        let ancien = colis[i].statutEffectif
        colis[i].transporteurId = res.carrier
        colis[i].urlSuivi = res.tracking_url
        colis[i].derniereMaj = Date()
        colis[i].noteServeur = res.note

        if res.driver_lat != nil || res.driver_lon != nil || res.driver_stops_remaining != nil
            || !(res.driver_window?.isEmpty ?? true) || !(res.driver_live_url?.isEmpty ?? true) {
            let exist = colis[i].suiviLivreur
            let hasGPS = res.driver_lat != nil && res.driver_lon != nil
            let merged = SuiviLivreur(
                latitude: res.driver_lat ?? exist?.latitude,
                longitude: res.driver_lon ?? exist?.longitude,
                arretsRestants: res.driver_stops_remaining ?? exist?.arretsRestants,
                creneau: res.driver_window ?? exist?.creneau,
                urlSuiviEnDirect: res.driver_live_url ?? exist?.urlSuiviEnDirect,
                source: DirectTrackingEngine.libelleSource(res.source),
                dernierePositionDate: hasGPS ? Date() : exist?.dernierePositionDate
            )
            colis[i].suiviLivreur = merged.aInfosUtiles ? merged : nil
        }

        var doitMettreEnCachePOD = false
        if !(res.pod_photo_url?.isEmpty ?? true) || !(res.pod_portal_url?.isEmpty ?? true) {
            let exist = colis[i].photoTransporteur
            let newRemote = (res.pod_photo_url?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            let newPortal = (res.pod_portal_url?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            let newCaption = (res.pod_caption?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            let merged = PreuvePhotoTransporteur(
                fichierLocal: exist?.fichierLocal,
                urlDistante: newRemote ?? exist?.urlDistante,
                urlPortailOfficiel: newPortal ?? exist?.urlPortailOfficiel,
                source: DirectTrackingEngine.libelleSource(res.source),
                dateCapture: exist?.dateCapture ?? Date(),
                legende: newCaption ?? exist?.legende
            )
            if merged.aContenu {
                colis[i].photoTransporteur = merged
                if merged.urlDistante != nil && !merged.aFichierLocal {
                    doitMettreEnCachePOD = true
                }
            }
        }

        if res.live && !res.events.isEmpty {
            colis[i].statut = StatutColis(rawValue: res.status) ?? .inTransit
            colis[i].progression = max(0.08, min(1.0, res.progress))
            colis[i].etaTexte = res.eta
            if let eta = res.eta {
                let dateETA = TrackingClient.parseDate(eta)
                // Ne remplace jamais une date valide par .distantPast si le transporteur
                // renvoie un format ETA inconnu ou une valeur malformée.
                if dateETA > .distantPast {
                    colis[i].dateLivraisonEstimee = dateETA
                }
            }
            colis[i].lieuActuel = res.current_location
            if let lat = res.latitude, let lon = res.longitude {
                colis[i].latitude = lat
                colis[i].longitude = lon
            }
            colis[i].etapes = res.events.map { ev in
                EtapeColis(
                    date: TrackingClient.parseDate(ev.date),
                    titre: ev.title,
                    detail: ev.description,
                    lieu: ev.location,
                    statut: StatutColis(rawValue: ev.status) ?? .inTransit,
                    latitude: ev.lat,
                    longitude: ev.lon,
                    source: ev.source,
                    estTransfert: ev.is_handoff
                )
            }
            if let dernier = colis[i].dernierEvenement {
                colis[i].statut = colis[i].statutEffectif
                colis[i].progression = colis[i].statutEffectif.progressionDefaut
                colis[i].lieuActuel = dernier.lieu
            }
        }
        if colis[i].estDisponibleRetrait {
            colis[i].suiviLivreur = nil
        }
        if colis[i].statutEffectif == .delivered && colis[i].dateLivraison == nil {
            colis[i].dateLivraison = colis[i].etapes.filter { $0.statut == .delivered }.max(by: { $0.date < $1.date })?.date ?? colis[i].dateDernierEvenement ?? Date()
        }
        if colis[i].statutEffectif == .delivered {
            colis[i].suiviLivreur = nil
        }
        let finalUpdated = colis[i]
        if finalUpdated.statutEffectif == .delivered {
            NotificationsManager.shared.annulerRappelRetrait(colisId: finalUpdated.id)
        }
        sauvegarder()
        NotificationsManager.shared.notifierChangementStatut(colis: finalUpdated, ancienStatut: ancien)
        await LiveActivityManager.shared.mettreAJour(colis: finalUpdated)
        if finalUpdated.estLivraisonAujourdhui {
            await LiveActivityManager.shared.synchroniserAutoActivation(colis: colis)
        }
        if doitMettreEnCachePOD {
            Task { await self.assurerPhotoTransporteurLocale(colisId: colisId) }
        }
    }

    @discardableResult
    func rafraichir(colisId: UUID, force: Bool = false) async -> Bool {
        guard let idx = colis.firstIndex(where: { $0.id == colisId }) else { return false }
        if colis[idx].estDemo { return true }
        let numero = colis[idx].numeroSuivi
        let carrierId = colis[idx].transporteurId

        // Mode autonome Kargo 2.0 : moteur direct intégré pour les 73 transporteurs du catalogue.
        if !serveurPersonnelActive {
            let res = await DirectTrackingEngine.shared.track(rawNumber: numero, carrierId: carrierId, force: force)
            await appliquerReponseServeur(res, colisId: colisId)
            return res.live && !res.events.isEmpty
        }

        do {
            let res = try await client.track(baseURL: urlServeurActive ?? serveurURL, number: numero, carrierId: carrierId, force: force)
            serveurEnLigne = true
            urlServeurActive = res.usedBaseURL
            await appliquerReponseServeur(res.response, colisId: colisId)
            return res.response.live && !res.response.events.isEmpty
        } catch TrackingClientError.unauthorized {
            authErreur = true
            return false
        } catch {
            serveurEnLigne = false
            // Secours transparent par le moteur local intégré si le serveur personnel est injoignable.
            let res = await DirectTrackingEngine.shared.track(rawNumber: numero, carrierId: carrierId, force: force)
            await appliquerReponseServeur(res, colisId: colisId)
            return res.live && !res.events.isEmpty
        }
    }

    /// Applique un historique obtenu directement depuis un transporteur public.
    private func appliquerEvenementsLocaux(_ events: [EtapeColis], index: Int, ancienStatut: StatutColis) {
        guard let dernier = events.max(by: { $0.date < $1.date }) else { return }
        colis[index].etapes = events
        colis[index].statut = dernier.statut
        colis[index].progression = dernier.statut.progressionDefaut
        colis[index].lieuActuel = dernier.lieu
        colis[index].derniereMaj = Date()
        if colis[index].statutEffectif == .delivered && colis[index].dateLivraison == nil {
            colis[index].dateLivraison = events.filter { $0.statut == .delivered }.max(by: { $0.date < $1.date })?.date ?? dernier.date
        }
        let updated = colis[index]
        if updated.statutEffectif == .delivered {
            NotificationsManager.shared.annulerRappelRetrait(colisId: updated.id)
        }
        sauvegarder()
        NotificationsManager.shared.notifierChangementStatut(colis: updated, ancienStatut: ancienStatut)
        Task { await LiveActivityManager.shared.mettreAJour(colis: updated) }
    }

    // --- Gmail + enrichissement auto des codes de retrait & géocodage point relais ---

    func connecterGmail(email: String, appPassword: String) async throws {
        guard serveurPersonnelActive else {
            try await connecterGmailIMAP(email: email, appPassword: appPassword)
            return
        }
        let res = try await client.gmailConnect(baseURL: urlServeurActive ?? serveurURL, email: email, appPassword: appPassword)
        gmailStatus = res.status
        urlServeurActive = res.usedBaseURL
        serveurEnLigne = true
        KargoHaptics.success()
        afficherBandeau("Gmail connecté !")
    }

    func connecterGmailIMAP(email: String, appPassword: String) async throws {
        let status = try await GmailIMAPService.shared.testerEtConnecter(email: email, appPassword: appPassword)
        gmailStatus = status
        clesRevision += 1
        KargoHaptics.success()
        afficherBandeau("Gmail connecté en direct (\(status.email_masked ?? "compte Google")) !")
    }

    func deconnecterGmailIMAP() {
        GmailIMAPService.shared.deconnecter()
        rafraichirEtatLocal()
        KargoHaptics.impact(.light)
        afficherBandeau("Compte Gmail direct déconnecté.")
    }

    func deconnecterGmail() async throws {
        var deconnecteLocal = false
        if GmailIMAPService.shared.estConnecte {
            GmailIMAPService.shared.deconnecter()
            deconnecteLocal = true
        }
        if GmailOAuthService.shared.estConnecte {
            await deconnecterGmailOAuth()
            deconnecteLocal = true
        }
        if deconnecteLocal {
            rafraichirEtatLocal()
            if !serveurPersonnelActive {
                afficherBandeau("Compte Gmail déconnecté.")
                return
            }
        }
        guard serveurPersonnelActive else { throw TrackingClientError.serverError("La gestion Gmail via le mini-PC est désactivée en mode local.") }
        let res = try await client.gmailDisconnect(baseURL: urlServeurActive ?? serveurURL)
        gmailStatus = res.status
        urlServeurActive = res.usedBaseURL
        afficherBandeau("Gmail déconnecté.")
    }

    func connecterGmailOAuth(clientId: String? = nil) async throws {
        if let clientId {
            GmailOAuthService.shared.sauvegarderClientId(clientId)
        }
        let status = try await GmailOAuthService.shared.connecter()
        gmailStatus = status
        clesRevision += 1
        KargoHaptics.success()
        afficherBandeau("Gmail connecté (\(status.email_masked ?? "compte Google")) !")
    }

    func deconnecterGmailOAuth() async {
        await GmailOAuthService.shared.deconnecter()
        gmailStatus = GmailOAuthService.shared.statutLocal()
        clesRevision += 1
        KargoHaptics.impact(.light)
        afficherBandeau("Compte Gmail déconnecté.")
    }

    func analyserTexteEmailColle(_ texte: String) -> [GmailParcelDTO] {
        GmailEmailParser.parsePastedText(texte)
    }

    @discardableResult
    func traiterDeepLinkImportEmail(_ url: URL, pressePapiers: String? = nil) -> Bool {
        guard url.scheme?.lowercased() == "kargo",
              url.host?.lowercased() == "import-email" else {
            return false
        }
        let found = GmailEmailParser.parseImportEmailURL(url, fallbackText: pressePapiers)
        guard !found.isEmpty else {
            KargoHaptics.warning()
            afficherBandeau("Aucun numéro de suivi détecté dans l'e-mail importé.")
            return true
        }
        emailImportCandidats = found
        emailImportScannedCount = 1
        afficherApercuImportEmail = true
        Task {
            let enrichis = await self.enrichirExistantsDepuisGmail(found)
            if enrichis > 0 {
                self.afficherBandeau("\(enrichis) colis enrichi(s) depuis l'e-mail !")
            }
        }
        return true
    }

    func analyserGmail(days: Int = 45) async throws -> (parcels: [GmailParcelDTO], scanned: Int) {
        enSyncGmail = true
        defer { enSyncGmail = false }

        if GmailIMAPService.shared.estConnecte {
            let res = try await GmailIMAPService.shared.analyserMessages(days: days)
            dernierScanGmailCount = res.scanned
            gmailStatus = GmailIMAPService.shared.statutLocal()
            let enrichis = await enrichirExistantsDepuisGmail(res.parcels)
            if enrichis > 0 {
                afficherBandeau("\(enrichis) colis enrichi(s) depuis Gmail !")
            }
            return (res.parcels, res.scanned)
        }

        if GmailOAuthService.shared.estConnecte {
            let res = try await GmailOAuthService.shared.analyserMessages(days: days)
            dernierScanGmailCount = res.scanned
            gmailStatus = GmailOAuthService.shared.statutLocal()
            let enrichis = await enrichirExistantsDepuisGmail(res.parcels)
            if enrichis > 0 {
                afficherBandeau("\(enrichis) colis enrichi(s) depuis Gmail !")
            }
            return (res.parcels, res.scanned)
        }

        guard serveurPersonnelActive else {
            throw TrackingClientError.serverError("Connecte ta boîte Gmail directement (ou colle un e-mail) dans Réglages › Gmail.")
        }

        let res = try await client.gmailSync(baseURL: urlServeurActive ?? serveurURL, days: days)
        urlServeurActive = res.usedBaseURL
        serveurEnLigne = true
        dernierScanGmailCount = res.sync.scanned
        if let st = try? await client.gmailStatus(baseURL: res.usedBaseURL) {
            gmailStatus = st.status
        }
        // Enrichit automatiquement les colis déjà suivis avec les codes de retrait / dates limites / lieux point relais détectés
        let enrichis = await enrichirExistantsDepuisGmail(res.sync.parcels)
        if enrichis > 0 {
            afficherBandeau("\(enrichis) colis enrichi(s) avec code/point relais !")
        }
        return (res.sync.parcels, res.sync.scanned)
    }

    /// Synchro Gmail silencieuse (au lancement/foreground espacée de 30 min ou au pull-to-refresh)
    /// pour remonter automatiquement les nouveaux colis, vrais noms produits, codes PIN et photos livreur.
    func synchroniserGmailSilencieusementSiConnecte(forcer: Bool = false) async {
        guard !KargoRuntime.estModeUITest else { return }
        guard KargoReglagesPartages.syncGmailAuto else { return }
        guard gmailConnecteLocal, !enSyncGmail else { return }
        if !forcer, let last = lastAutoGmailSyncAt, Date().timeIntervalSince(last) < 30 * 60 {
            return
        }
        lastAutoGmailSyncAt = Date()
        do {
            let scan = try await analyserGmail(days: 14)
            let nouveaux = scan.parcels.filter { !estDejaSuivi($0.tracking_number) }
            if !nouveaux.isEmpty {
                let imported = await importerColisGmail(nouveaux)
                if imported > 0 {
                    afficherBandeau("\(imported) colis trouvé\(imported > 1 ? "s" : "") dans Gmail.")
                }
            }
        } catch {
            // Silencieux : ne dérange jamais l'utilisateur hors ligne ou si le mot de passe d'application expire
        }
    }

    func estDejaSuivi(_ trackingNumber: String) -> Bool {
        let code = Transporteur.normaliser(trackingNumber)
        return colis.contains { $0.numeroSuivi == code }
    }

    func peutEnrichir(_ dto: GmailParcelDTO) -> Bool {
        let code = Transporteur.normaliser(dto.tracking_number)
        guard let existing = colis.first(where: { $0.numeroSuivi == code }) else { return false }
        let hasBetterName = !dto.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !GmailEmailParser.estNomGenerique(dto.title, transporteur: dto.carrier_name, marchand: dto.merchant)
            && GmailEmailParser.estNomGenerique(existing.nom, transporteur: existing.transporteur.nom, marchand: existing.marchand)
        let hasNewPin = !(dto.pickup_code?.isEmpty ?? true) && existing.codeRetrait != dto.pickup_code
        let hasNewDeadline = !(dto.pickup_deadline?.isEmpty ?? true) && existing.dateLimiteRetrait == nil
        let hasNewLoc = !(dto.pickup_location?.isEmpty ?? true) && (existing.noteRelais?.isEmpty ?? true || existing.pickupLat == nil)
        let hasNewDriver = (!(dto.live_tracking_url?.isEmpty ?? true) && existing.suiviLivreur?.urlSuiviEnDirect == nil)
            || (!(dto.delivery_window?.isEmpty ?? true) && existing.suiviLivreur?.creneau == nil)
            || (dto.stops_remaining != nil && existing.suiviLivreur?.arretsRestants == nil)
        let hasNewPOD = (!(dto.pod_photo_data_base64?.isEmpty ?? true) && !(existing.photoTransporteur?.aFichierLocal ?? false))
            || (!(dto.pod_photo_url?.isEmpty ?? true) && existing.photoTransporteur?.urlDistante == nil)
            || (!(dto.pod_portal_url?.isEmpty ?? true) && existing.photoTransporteur?.urlPortailOfficiel == nil)
        return hasBetterName || hasNewPin || hasNewDeadline || hasNewLoc || hasNewDriver || hasNewPOD
    }

    @discardableResult
    func enrichirExistantsDepuisGmail(_ parcels: [GmailParcelDTO]) async -> Int {
        var count = 0
        for dto in parcels {
            let code = Transporteur.normaliser(dto.tracking_number)
            guard let i = colis.firstIndex(where: { $0.numeroSuivi == code }) else { continue }
            var changed = false

            let nouveauNom = dto.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !nouveauNom.isEmpty,
               !GmailEmailParser.estNomGenerique(nouveauNom, transporteur: dto.carrier_name, marchand: dto.merchant),
               GmailEmailParser.estNomGenerique(colis[i].nom, transporteur: colis[i].transporteur.nom, marchand: colis[i].marchand) {
                colis[i].nom = nouveauNom
                if colis[i].marchand.isEmpty || colis[i].marchand == colis[i].transporteur.nom {
                    if !dto.merchant.isEmpty && dto.merchant != "Marchand" {
                        colis[i].marchand = dto.merchant
                    }
                }
                changed = true
            }

            if let pin = dto.pickup_code?.trimmingCharacters(in: .whitespacesAndNewlines), !pin.isEmpty,
               colis[i].codeRetrait != pin {
                colis[i].codeRetrait = pin
                changed = true
            }
            if let loc = dto.pickup_location?.trimmingCharacters(in: .whitespacesAndNewlines), !loc.isEmpty {
                if colis[i].noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true {
                    colis[i].noteRelais = loc
                    changed = true
                }
                if let lat = dto.pickup_lat, let lon = dto.pickup_lon {
                    colis[i].pickupLat = lat
                    colis[i].pickupLon = lon
                    changed = true
                } else if !estModeTest && (colis[i].pickupLat == nil || colis[i].pickupLon == nil) {
                    let targetId = colis[i].id
                    if let coords = await geocoderLieuExact(loc),
                       let refreshedIdx = colis.firstIndex(where: { $0.id == targetId }) {
                        colis[refreshedIdx].pickupLat = coords.lat
                        colis[refreshedIdx].pickupLon = coords.lon
                        changed = true
                    }
                }
            }
            guard let curIdx = colis.firstIndex(where: { $0.numeroSuivi == code }) else { continue }
            if let dl = dto.pickup_deadline, !dl.isEmpty, colis[curIdx].dateLimiteRetrait == nil {
                colis[curIdx].dateLimiteRetrait = TrackingClient.parseDate(dl)
                colis[curIdx].rappelRetraitActif = true
                changed = true
            }
            if dto.live_tracking_url != nil || dto.delivery_window != nil || dto.stops_remaining != nil {
                var drv = colis[curIdx].suiviLivreur ?? SuiviLivreur()
                if let u = dto.live_tracking_url, !u.isEmpty, drv.urlSuiviEnDirect != u {
                    drv.urlSuiviEnDirect = u
                    changed = true
                }
                if let w = dto.delivery_window, !w.isEmpty, drv.creneau != w {
                    drv.creneau = w
                    changed = true
                }
                if let stops = dto.stops_remaining, drv.arretsRestants != stops {
                    drv.arretsRestants = stops
                    changed = true
                }
                if drv.source == nil { drv.source = "E-mail transporteur" }
                if drv.aInfosUtiles {
                    colis[curIdx].suiviLivreur = drv
                }
            }
            if !(dto.pod_photo_data_base64?.isEmpty ?? true) || !(dto.pod_photo_url?.isEmpty ?? true) || !(dto.pod_portal_url?.isEmpty ?? true) {
                let existPOD = colis[curIdx].photoTransporteur
                var localFile = existPOD?.fichierLocal
                if !estModeTest, localFile == nil, let b64 = dto.pod_photo_data_base64, let raw = Data(base64Encoded: b64) {
                    localFile = await PreuveDepotStorage.sauvegarderPhotoTransporteurAsync(data: raw, colisId: colis[curIdx].id)
                }
                let mergedPOD = PreuvePhotoTransporteur(
                    fichierLocal: localFile,
                    urlDistante: dto.pod_photo_url ?? existPOD?.urlDistante,
                    urlPortailOfficiel: dto.pod_portal_url ?? existPOD?.urlPortailOfficiel,
                    source: "E-mail \(dto.carrier_name)",
                    dateCapture: TrackingClient.parseDate(dto.email_date),
                    legende: dto.pod_caption ?? existPOD?.legende
                )
                if mergedPOD.aContenu && mergedPOD != existPOD {
                    colis[curIdx].photoTransporteur = mergedPOD
                    preuvesRevision += 1
                    changed = true
                    if !estModeTest, mergedPOD.urlDistante != nil && !mergedPOD.aFichierLocal {
                        let targetId = colis[curIdx].id
                        Task { await self.assurerPhotoTransporteurLocale(colisId: targetId) }
                    }
                }
            }

            if changed {
                colis[curIdx].derniereMaj = Date()
                let updated = colis[curIdx]
                count += 1
                if !estModeTest {
                    _ = await NotificationsManager.shared.programmerRappelRetrait(colis: updated)
                    await LiveActivityManager.shared.mettreAJour(colis: updated)
                }
            }
        }
        if count > 0 && !estModeTest {
            sauvegarder()
            await synchroniserMultiAppareils(silencieux: true)
        }
        return count
    }

    func importerColisGmail(_ selection: [GmailParcelDTO]) async -> Int {
        var nouveauxIds: [UUID] = []
        for dto in selection {
            let code = Transporteur.normaliser(dto.tracking_number)
            if colis.contains(where: { $0.numeroSuivi == code }) {
                continue
            }
            let deadlineDate = dto.pickup_deadline.map { TrackingClient.parseDate($0) }
            var pLat = dto.pickup_lat
            var pLon = dto.pickup_lon
            if !estModeTest, (pLat == nil || pLon == nil), let loc = dto.pickup_location, !loc.isEmpty {
                if let coords = await geocoderLieuExact(loc) {
                    pLat = coords.lat
                    pLon = coords.lon
                }
            }
            let c = Colis(
                numeroSuivi: code,
                nom: dto.title.isEmpty ? "Colis \(dto.merchant)" : dto.title,
                marchand: dto.merchant,
                transporteurId: dto.carrier,
                statut: (dto.pickup_code != nil) ? .outForDelivery : .shipped,
                progression: (dto.pickup_code != nil) ? 0.88 : 0.30,
                etaTexte: nil,
                lieuActuel: dto.pickup_location ?? "",
                latitude: pLat,
                longitude: pLon,
                etapes: [
                    EtapeColis(
                        date: TrackingClient.parseDate(dto.email_date),
                        titre: (dto.pickup_code != nil) ? "Disponible en point relais (Gmail)" : "Détecté dans Gmail",
                        detail: dto.email_subject,
                        lieu: dto.pickup_location ?? "",
                        statut: (dto.pickup_code != nil) ? .outForDelivery : .shipped,
                        latitude: pLat,
                        longitude: pLon
                    )
                ],
                urlSuivi: dto.tracking_url,
                sourceEmail: true,
                estDemo: false,
                dateAjout: TrackingClient.parseDate(dto.email_date),
                codeRetrait: dto.pickup_code,
                noteRelais: dto.pickup_location,
                pickupLat: pLat,
                pickupLon: pLon,
                dateLimiteRetrait: deadlineDate,
                rappelRetraitActif: deadlineDate != nil,
                suiviLivreur: {
                    let drv = SuiviLivreur(
                        arretsRestants: dto.stops_remaining,
                        creneau: dto.delivery_window,
                        urlSuiviEnDirect: dto.live_tracking_url,
                        source: "E-mail transporteur"
                    )
                    return drv.aInfosUtiles ? drv : nil
                }(),
                photoTransporteur: {
                    let pod = PreuvePhotoTransporteur(
                        urlDistante: dto.pod_photo_url,
                        urlPortailOfficiel: dto.pod_portal_url,
                        source: "E-mail \(dto.carrier_name)",
                        dateCapture: TrackingClient.parseDate(dto.email_date),
                        legende: dto.pod_caption
                    )
                    return pod.aContenu ? pod : nil
                }()
            )
            var colisFinal = c
            if !estModeTest, let b64 = dto.pod_photo_data_base64, let raw = Data(base64Encoded: b64),
               let savedFile = await PreuveDepotStorage.sauvegarderPhotoTransporteurAsync(data: raw, colisId: c.id) {
                var pod = colisFinal.photoTransporteur ?? PreuvePhotoTransporteur(source: "E-mail \(dto.carrier_name)", dateCapture: TrackingClient.parseDate(dto.email_date), legende: dto.pod_caption)
                pod.fichierLocal = savedFile
                colisFinal.photoTransporteur = pod
                preuvesRevision += 1
            }
            colis.insert(colisFinal, at: 0)
            nouveauxIds.append(colisFinal.id)
            if !estModeTest, let pod = colisFinal.photoTransporteur, pod.urlDistante != nil && !pod.aFichierLocal {
                let targetId = colisFinal.id
                Task { await self.assurerPhotoTransporteurLocale(colisId: targetId) }
            }
            if !estModeTest, colisFinal.rappelRetraitActif {
                _ = await NotificationsManager.shared.programmerRappelRetrait(colis: colisFinal)
            }
        }
        sauvegarder()
        if !estModeTest, !nouveauxIds.isEmpty {
            KargoHaptics.success()
            afficherBandeau("\(nouveauxIds.count) colis importé(s) · actualisation…")
            await withTaskGroup(of: Void.self) { group in
                for id in nouveauxIds {
                    group.addTask { await self.rafraichir(colisId: id) }
                }
            }
            await synchroniserMultiAppareils(silencieux: true)
            await LiveActivityManager.shared.synchroniserAutoActivation(colis: colis)
        }
        return nouveauxIds.count
    }

    func synchroniserGmail(days: Int = 45) async throws -> Int {
        guard !estModeTest else { return 0 }
        let scan = try await analyserGmail(days: days)
        let nouveaux = scan.parcels.filter { !estDejaSuivi($0.tracking_number) }
        if nouveaux.isEmpty {
            afficherBandeau("Aucun nouveau colis trouvé (\(scan.scanned) e-mails analysés).")
            return 0
        }
        return await importerColisGmail(nouveaux)
    }

    func archiver(_ id: UUID, archive: Bool = true) {
        guard let i = colis.firstIndex(where: { $0.id == id }) else { return }
        colis[i].archive = archive
        colis[i].derniereMaj = Date()
        if archive {
            NotificationsManager.shared.annulerRappelRetrait(colisId: id)
            Task { await LiveActivityManager.shared.desepingler(colisId: id.uuidString) }
        }
        sauvegarder()
        KargoHaptics.impact(.light)
        afficherBandeau(archive ? "Colis archivé." : "Colis restauré.")
        Task { await synchroniserMultiAppareils(silencieux: true) }
    }

    func renommer(_ id: UUID, nouveauNom: String) {
        guard let i = colis.firstIndex(where: { $0.id == id }) else { return }
        let propre = nouveauNom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return }
        colis[i].nom = propre
        colis[i].derniereMaj = Date()
        let updated = colis[i]
        sauvegarder()
        Task {
            await LiveActivityManager.shared.mettreAJour(colis: updated)
            await synchroniserMultiAppareils(silencieux: true)
        }
    }

    func modifierColis(
        id: UUID,
        nom: String,
        transporteurId: String,
        marchand: String,
        codeRetrait: String,
        noteRelais: String,
        dateLimiteRetrait: Date?,
        rappelRetraitActif: Bool,
        estRetour: Bool? = nil,
        colisOrigineId: UUID? = nil,
        rappelRetractationActif: Bool? = nil,
        dateLimiteRenvoi: Date? = nil,
        dateEnvoiRetour: Date? = nil,
        statutRetour: StatutRetour? = nil,
        dateRemboursement: Date? = nil
    ) async {
        guard let i = colis.firstIndex(where: { $0.id == id }) else { return }
        let propreNom = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        let propreMarchand = marchand.trimmingCharacters(in: .whitespacesAndNewlines)
        let proprePin = codeRetrait.trimmingCharacters(in: .whitespacesAndNewlines)
        let propreNote = noteRelais.trimmingCharacters(in: .whitespacesAndNewlines)
        let ancienneNote = colis[i].noteRelais ?? ""

        if !propreNom.isEmpty { colis[i].nom = propreNom }
        colis[i].transporteurId = transporteurId
        colis[i].urlSuivi = Transporteur.trouver(transporteurId).url(pour: colis[i].numeroSuivi)?.absoluteString
        colis[i].marchand = propreMarchand.isEmpty ? Transporteur.trouver(transporteurId).nom : propreMarchand
        colis[i].codeRetrait = proprePin.isEmpty ? nil : proprePin
        colis[i].noteRelais = propreNote.isEmpty ? nil : propreNote
        colis[i].dateLimiteRetrait = dateLimiteRetrait
        colis[i].rappelRetraitActif = rappelRetraitActif && dateLimiteRetrait != nil
        if let estRetour {
            colis[i].estRetour = estRetour
            colis[i].colisOrigineId = estRetour ? colisOrigineId : nil
            if estRetour {
                colis[i].rappelRetractationActif = false
                colis[i].dateLimiteRenvoi = dateLimiteRenvoi
                colis[i].dateEnvoiRetour = dateEnvoiRetour
                colis[i].statutRetour = statutRetour ?? .aPreparer
                colis[i].dateRemboursement = dateRemboursement
                NotificationsManager.shared.annulerRappelRetractation(colisId: id)
            } else {
                colis[i].dateLimiteRenvoi = nil
                colis[i].dateEnvoiRetour = nil
                colis[i].statutRetour = .aPreparer
                colis[i].dateRemboursement = nil
            }
        }
        if let rappelRetractationActif, !colis[i].estRetour {
            colis[i].rappelRetractationActif = rappelRetractationActif
        }
        colis[i].derniereMaj = Date()

        // Géocodage automatique haute précision si l'adresse du point relais a changé ou n'a pas encore de coordonnées
        var geocodedRelay = false
        if propreNote.isEmpty {
            colis[i].pickupLat = nil
            colis[i].pickupLon = nil
        } else if propreNote != ancienneNote || colis[i].pickupLat == nil || colis[i].pickupLon == nil {
            if let coords = await geocoderLieuExact(propreNote) {
                guard let idx = colis.firstIndex(where: { $0.id == id }) else { return }
                colis[idx].pickupLat = coords.lat
                colis[idx].pickupLon = coords.lon
                geocodedRelay = true
            }
        }

        guard let finalIdx = colis.firstIndex(where: { $0.id == id }) else { return }
        let updated = colis[finalIdx]
        sauvegarder()
        KargoHaptics.success()
        await LiveActivityManager.shared.mettreAJour(colis: updated)
        await synchroniserMultiAppareils(silencieux: true)

        let msgRappel = await NotificationsManager.shared.programmerRappelRetrait(colis: updated)
        let msgRetractation = updated.estDansFenetreRetractation
            ? await NotificationsManager.shared.programmerRappelRetractation(colis: updated)
            : nil
        if let msgRappel {
            afficherBandeau(msgRappel)
        } else if let msgRetractation {
            afficherBandeau(msgRetractation)
        } else if geocodedRelay {
            afficherBandeau("Modifications enregistrées · point relais épinglé sur la carte !")
        } else {
            afficherBandeau("Modifications enregistrées.")
        }
    }

    /// Confirme le retrait au point relais et archive le colis sans supprimer son historique.
    func marquerCommeRetire(_ id: UUID) {
        guard let i = colis.firstIndex(where: { $0.id == id }) else { return }
        let maintenant = Date()
        let ancien = colis[i].statutEffectif
        let lieu = colis[i].noteRelais ?? colis[i].lieuExactAffiche
        colis[i].statut = .delivered
        colis[i].progression = 1.0
        colis[i].dateLivraison = maintenant
        colis[i].derniereMaj = maintenant
        colis[i].etapes.insert(EtapeColis(date: maintenant, titre: "Retiré au point relais", detail: "Retrait confirmé manuellement dans Kargo.", lieu: lieu, statut: .delivered), at: 0)
        colis[i].archive = true
        let updated = colis[i]
        NotificationsManager.shared.annulerRappelRetrait(colisId: id)
        sauvegarder()
        KargoHaptics.success()
        NotificationsManager.shared.notifierChangementStatut(colis: updated, ancienStatut: ancien)
        Task {
            await LiveActivityManager.shared.desepingler(colisId: id.uuidString)
            await synchroniserMultiAppareils(silencieux: true)
        }
        afficherBandeau("Colis retiré et archivé. Tu peux le restaurer depuis Archives.")
    }

    func marquerCommeLivre(_ id: UUID) {
        guard let i = colis.firstIndex(where: { $0.id == id }) else { return }
        let ancien = colis[i].statut
        colis[i].statut = .delivered
        colis[i].progression = 1.0
        if colis[i].dateLivraison == nil {
            colis[i].dateLivraison = Date()
        }
        colis[i].derniereMaj = Date()
        colis[i].etapes.insert(
            EtapeColis(
                date: Date(),
                titre: "Marqué comme livré",
                detail: "Validation manuelle depuis Kargo.",
                lieu: colis[i].lieuExactAffiche,
                statut: .delivered,
                latitude: colis[i].coordonneeActuelle?.latitude,
                longitude: colis[i].coordonneeActuelle?.longitude
            ),
            at: 0
        )
        let updated = colis[i]
        NotificationsManager.shared.annulerRappelRetrait(colisId: id)
        sauvegarder()
        KargoHaptics.success()
        NotificationsManager.shared.notifierChangementStatut(colis: updated, ancienStatut: ancien)
        Task {
            await LiveActivityManager.shared.mettreAJour(colis: updated)
            await synchroniserMultiAppareils(silencieux: true)
        }
        afficherBandeau("Colis marqué comme livré !")
    }

    func retoursLies(pour origineId: UUID) -> [Colis] {
        colis.filter { $0.estRetour && $0.colisOrigineId == origineId }
            .sorted { $0.dateAjout > $1.dateAjout }
    }

    func colisOrigine(pour retour: Colis) -> Colis? {
        guard let oid = retour.colisOrigineId else { return nil }
        return colis.first { $0.id == oid }
    }

    func assurerPreuveLocale(pour nomFichier: String?) async {
        guard serveurPersonnelActive else { return }
        guard let nom = nomFichier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !nom.isEmpty,
              !PreuveDepotStorage.existe(nomFichier: nom),
              !preuvesEnTelechargement.contains(nom) else {
            return
        }
        preuvesEnTelechargement.insert(nom)
        defer { preuvesEnTelechargement.remove(nom) }
        do {
            let res = try await client.telechargerPreuve(baseURL: urlServeurActive ?? serveurURL, nomFichier: nom)
            urlServeurActive = res.usedBaseURL
            serveurEnLigne = true
            authErreur = false
            if let data = res.data, PreuveDepotStorage.enregistrerData(data, nomFichier: nom) {
                preuvesRevision += 1
            }
        } catch TrackingClientError.unauthorized {
            authErreur = true
        } catch {
            // Silencieux : le téléchargement pourra être retenté à la prochaine ouverture
        }
    }

    /// Télécharge et met en cache localement (hors-ligne) la photo de livraison du transporteur si elle possède une URL distante.
    @discardableResult
    func assurerPhotoTransporteurLocale(colisId: UUID) async -> Bool {
        guard let idx = colis.firstIndex(where: { $0.id == colisId }),
              let pod = colis[idx].photoTransporteur,
              !pod.aFichierLocal,
              let url = pod.urlImageValide else {
            return false
        }
        let lockKey = "pod-\(colisId.uuidString)"
        guard !preuvesEnTelechargement.contains(lockKey) else { return false }
        preuvesEnTelechargement.insert(lockKey)
        defer { preuvesEnTelechargement.remove(lockKey) }

        guard let nomFichier = await PreuveDepotStorage.telechargerEtMettreEnCachePhotoTransporteur(url: url, colisId: colisId) else {
            return false
        }
        guard let curIdx = colis.firstIndex(where: { $0.id == colisId }) else {
            PreuveDepotStorage.supprimer(nomFichier: nomFichier)
            return false
        }
        if let ancien = colis[curIdx].photoTransporteur?.fichierLocal, ancien != nomFichier {
            PreuveDepotStorage.supprimer(nomFichier: ancien)
        }
        var updatedPod = colis[curIdx].photoTransporteur ?? pod
        updatedPod.fichierLocal = nomFichier
        if updatedPod.dateCapture == nil { updatedPod.dateCapture = Date() }
        colis[curIdx].photoTransporteur = updatedPod
        colis[curIdx].derniereMaj = Date()
        sauvegarder()
        preuvesRevision += 1
        return true
    }

    /// Enregistre une photo transporteur depuis un lien HTTPS collé (télécharge et met en cache si image directe, sinon conserve le portail POD).
    @discardableResult
    func enregistrerPhotoTransporteurDepuisURL(colisId: UUID, urlRaw: String, legende: String? = nil) async -> Bool {
        let trimmed = urlRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard DirectTrackingEngine.estURLPhotoLivraisonValide(trimmed),
              let url = URL(string: trimmed),
              let idx = colis.firstIndex(where: { $0.id == colisId }) else {
            KargoHaptics.error()
            afficherBandeau("Lien photo HTTPS invalide.")
            return false
        }

        let cached = await PreuveDepotStorage.telechargerEtMettreEnCachePhotoTransporteur(url: url, colisId: colisId)
        guard let curIdx = colis.firstIndex(where: { $0.id == colisId }) else {
            if let cached { PreuveDepotStorage.supprimer(nomFichier: cached) }
            return false
        }
        let exist = colis[curIdx].photoTransporteur
        if let old = exist?.fichierLocal, let cached, old != cached {
            PreuveDepotStorage.supprimer(nomFichier: old)
        }
        let cleanCaption = legende?.trimmingCharacters(in: .whitespacesAndNewlines)
        colis[curIdx].photoTransporteur = PreuvePhotoTransporteur(
            fichierLocal: cached ?? exist?.fichierLocal,
            urlDistante: cached != nil || DirectTrackingEngine.estURLImageDirecte(trimmed) ? trimmed : exist?.urlDistante,
            urlPortailOfficiel: cached == nil && !DirectTrackingEngine.estURLImageDirecte(trimmed) ? trimmed : exist?.urlPortailOfficiel,
            source: "Lien transporteur",
            dateCapture: Date(),
            legende: (cleanCaption?.isEmpty == false ? cleanCaption : nil) ?? exist?.legende ?? "Photo du transporteur"
        )
        colis[curIdx].derniereMaj = Date()
        sauvegarder()
        preuvesRevision += 1
        KargoHaptics.success()
        afficherBandeau(cached != nil ? "Photo du transporteur enregistrée hors-ligne." : "Lien preuve officielle enregistré.")
        return true
    }

    /// Supprime la photo du transporteur locale/associée sans toucher à la preuve personnelle.
    func supprimerPhotoTransporteur(colisId: UUID) {
        guard let i = colis.firstIndex(where: { $0.id == colisId }) else { return }
        if let local = colis[i].photoTransporteur?.fichierLocal {
            PreuveDepotStorage.supprimer(nomFichier: local)
        }
        colis[i].photoTransporteur = nil
        colis[i].derniereMaj = Date()
        sauvegarder()
        preuvesRevision += 1
        KargoHaptics.impact(.light)
        afficherBandeau("Photo du transporteur retirée.")
    }

    func enregistrerPreuveDepot(colisId: UUID, data: Data, type: TypePreuveColis = .photoPersonnelle) {
        Task { await enregistrerPreuveDepotAsync(colisId: colisId, data: data, type: type) }
    }

    func enregistrerPreuveDepotAsync(colisId: UUID, data: Data, type: TypePreuveColis = .photoPersonnelle) async {
        guard colis.contains(where: { $0.id == colisId }) else { return }
        guard let nouveauFichier = await PreuveDepotStorage.sauvegarderAsync(data: data, colisId: colisId) else {
            KargoHaptics.error()
            afficherBandeau("Impossible d'enregistrer cette photo.")
            return
        }
        guard let i = colis.firstIndex(where: { $0.id == colisId }) else {
            PreuveDepotStorage.supprimer(nomFichier: nouveauFichier)
            return
        }
        let ancienFichier = colis[i].preuveDepotFichier
        let estDemo = colis[i].estDemo
        if let ancienFichier, ancienFichier != nouveauFichier {
            PreuveDepotStorage.supprimer(nomFichier: ancienFichier)
        }
        colis[i].preuveDepotFichier = nouveauFichier
        colis[i].preuveType = type
        colis[i].derniereMaj = Date()
        sauvegarder()
        preuvesRevision += 1
        KargoHaptics.success()
        afficherBandeau("\(type.libelle) enregistrée.")

        guard !estDemo, serveurPersonnelActive else { return }
        let jpegData = await Task.detached(priority: .utility) {
            PreuveDepotStorage.lireData(nomFichier: nouveauFichier)
        }.value
        if let jpegData {
            Task {
                do {
                    let res = try await client.uploadPreuve(
                        baseURL: urlServeurActive ?? serveurURL,
                        nomFichier: nouveauFichier,
                        data: jpegData
                    )
                    urlServeurActive = res.usedBaseURL
                    serveurEnLigne = true
                    authErreur = false
                    if let ancienFichier, ancienFichier != nouveauFichier {
                        _ = try? await client.supprimerPreuveServeur(
                            baseURL: urlServeurActive ?? serveurURL,
                            nomFichier: ancienFichier
                        )
                    }
                    await synchroniserMultiAppareils(silencieux: true)
                } catch TrackingClientError.unauthorized {
                    authErreur = true
                } catch TrackingClientError.clientError {
                    // Erreur 4xx définitive : ne pas mettre en file bloquante
                } catch {
                    FileAttentePreuves.ajouter(OperationPreuveEnAttente(nature: .upload, nomFichier: nouveauFichier))
                    rafraichirFilePreuves()
                }
            }
        }
    }

    /// Prédiction IA d'arrivée (cache local puis minipc / Gemini).
    func predictionIA(pour c: Colis, force: Bool = false) async -> PredictionIA? {
        if !force, let cache = PredictionIACache.charger(pour: c) {
            noterPrediction(cache, pour: c)
            return cache
        }
        if serveurPersonnelActive {
            do {
                let res = try await client.predireArrivee(baseURL: urlServeurActive ?? serveurURL, colis: c, force: force)
                urlServeurActive = res.usedBaseURL
                PredictionIACache.enregistrer(res.prediction, pour: c)
                noterPrediction(res.prediction, pour: c)
                return res.prediction
            } catch TrackingClientError.unauthorized {
                authErreur = true
            } catch {
                // Fallback sur le moteur IA local
            }
        }
        let locale = await LocalAIPredictionEngine.predire(colis: c, force: force)
        PredictionIACache.enregistrer(locale, pour: c)
        noterPrediction(locale, pour: c)
        return locale
    }

    func modifierTypePreuve(colisId: UUID, type: TypePreuveColis) {
        guard let i = colis.firstIndex(where: { $0.id == colisId }) else { return }
        colis[i].preuveType = type
        colis[i].derniereMaj = Date()
        sauvegarder()
    }

    /// Mémorise la prédiction, alerte si la date recule d'au moins 1 jour, et rafraîchit widget + Live Activity.
    func noterPrediction(_ p: PredictionIA, pour c: Colis) {
        guard c.estActif, let iso = p.dateEstimeeISO, iso.count >= 10 else { return }
        let precedente = HistoriquePredictionsIA.suivi(c.id)
        HistoriquePredictionsIA.enregistrer(p, colisId: c.id, transporteur: c.transporteur.nom)
        if let ancienISO = precedente?.derniereISO, ancienISO != iso,
           let ancienne = PredictionIA(dateEstimeeIA: "", dateEstimeeISO: ancienISO, confiance: 0, resume: "", impactFetes: nil, etapes: [], conseil: nil, source: "").dateISO,
           let nouvelle = p.dateISO,
           nouvelle.timeIntervalSince(ancienne) >= 20 * 3600,
           !HistoriquePredictionsIA.dejaNotifie(colisId: c.id, iso: iso) {
            HistoriquePredictionsIA.marquerNotifie(colisId: c.id, iso: iso)
            let jour = nouvelle.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide).day().month(.abbreviated))
            NotificationsManager.shared.notifierDecalageIA(colis: c, libelle: jour, iso: iso)
        }
        if precedente?.derniereISO != iso || precedente?.dernierLibelle != p.dateEstimeeIA {
            synchroniserWidget()
            Task { await LiveActivityManager.shared.mettreAJour(colis: c) }
        }
    }

    // --- File d'attente des preuves ---

    func rafraichirFilePreuves() {
        let ops = FileAttentePreuves.charger()
        pendingUploadCount = ops.filter { $0.nature == .upload }.count
        pendingDeleteCount = ops.filter { $0.nature == .suppression }.count
    }

    private func appliquerStatutPreuves(_ s: ServerProofsStatus?) {
        guard let s else { return }
        if let iso = s.derniere_purge {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
            dernierePurgePreuves = d
            UserDefaults.standard.set(d, forKey: "kargo_derniere_purge_preuves")
        }
        dernierNombrePurges = s.derniere_purge_supprimes
        nbPreuvesServeur = s.nb_preuves
        UserDefaults.standard.set(s.derniere_purge_supprimes, forKey: "kargo_dernier_nb_purges")
        UserDefaults.standard.set(s.nb_preuves, forKey: "kargo_nb_preuves_serveur")
    }

    /// Bouton Réglages : synchro + rejoue immédiatement la file, renvoie un message de retour.
    func relancerSynchroPreuves() async -> String {
        guard !enRelancepreuves else { return "" }
        guard serveurPersonnelActive else { return "Les preuves sont conservées localement. La synchronisation distante sera facultative dans Kargo 2.0." }
        enRelancepreuves = true
        defer { enRelancepreuves = false }
        await synchroniserMultiAppareils(silencieux: true)
        let ok = await rejouerFileAttentePreuves()
        rafraichirFilePreuves()
        let restant = pendingUploadCount + pendingDeleteCount
        if ok && restant == 0 {
            KargoHaptics.success()
            return "Preuves synchronisées avec le mini-PC."
        }
        return "\(restant) opération\(restant > 1 ? "s" : "") toujours en attente : mini-PC injoignable."
    }

    /// Rejoue les envois / suppressions de preuves échoués hors ligne.
    @discardableResult
    func rejouerFileAttentePreuves() async -> Bool {
        guard serveurPersonnelActive else { return false }
        guard !repriseFilePreuvesEnCours else { return true }
        repriseFilePreuvesEnCours = true
        defer {
            repriseFilePreuvesEnCours = false
            rafraichirFilePreuves()
        }
        let ops = FileAttentePreuves.charger()
        guard !ops.isEmpty else { return true }
        var toutOk = true
        for op in ops {
            do {
                switch op.nature {
                case .upload:
                    guard let data = PreuveDepotStorage.lireData(nomFichier: op.nomFichier) else {
                        FileAttentePreuves.retirer(op)
                        continue
                    }
                    let res = try await client.uploadPreuve(baseURL: urlServeurActive ?? serveurURL, nomFichier: op.nomFichier, data: data)
                    if res.ok { FileAttentePreuves.retirer(op) }
                case .suppression:
                    _ = try await client.supprimerPreuveServeur(baseURL: urlServeurActive ?? serveurURL, nomFichier: op.nomFichier)
                    FileAttentePreuves.retirer(op)
                }
            } catch TrackingClientError.unauthorized {
                authErreur = true
                return false
            } catch TrackingClientError.clientError {
                // Erreur 4xx définitive : retire l'opération pour éviter un blocage en tête de file
                FileAttentePreuves.retirer(op)
                continue
            } catch {
                toutOk = false
                continue
            }
        }
        return toutOk
    }

    func supprimerPreuveDepot(colisId: UUID) {
        guard let i = colis.firstIndex(where: { $0.id == colisId }) else { return }
        let ancienFichier = colis[i].preuveDepotFichier
        let estDemo = colis[i].estDemo
        if let ancienFichier {
            PreuveDepotStorage.supprimer(nomFichier: ancienFichier)
        }
        colis[i].preuveDepotFichier = nil
        colis[i].derniereMaj = Date()
        sauvegarder()
        preuvesRevision += 1
        KargoHaptics.impact(.light)
        afficherBandeau("Preuve de dépôt supprimée.")

        if let ancienFichier, !estDemo, serveurPersonnelActive {
            Task {
                do {
                    let res = try await client.supprimerPreuveServeur(
                        baseURL: urlServeurActive ?? serveurURL,
                        nomFichier: ancienFichier
                    )
                    urlServeurActive = res.usedBaseURL
                    serveurEnLigne = true
                    authErreur = false
                } catch TrackingClientError.unauthorized {
                    authErreur = true
                } catch TrackingClientError.clientError {
                    // Erreur 4xx définitive : ne pas mettre en file bloquante
                } catch {
                    FileAttentePreuves.ajouter(OperationPreuveEnAttente(nature: .suppression, nomFichier: ancienFichier))
                    rafraichirFilePreuves()
                }
                await synchroniserMultiAppareils(silencieux: true)
            }
        }
    }

    func basculerRappelRetractation(colisId: UUID, actif: Bool) async {
        guard let i = colis.firstIndex(where: { $0.id == colisId }) else { return }
        colis[i].rappelRetractationActif = actif
        colis[i].derniereMaj = Date()
        let updated = colis[i]
        sauvegarder()
        if actif {
            if let msg = await NotificationsManager.shared.programmerRappelRetractation(colis: updated) {
                KargoHaptics.success()
                afficherBandeau(msg)
            }
        } else {
            NotificationsManager.shared.annulerRappelRetractation(colisId: colisId)
            KargoHaptics.impact(.light)
            afficherBandeau("Rappel de rétractation désactivé.")
        }
        await synchroniserMultiAppareils(silencieux: true)
    }

    func supprimer(_ id: UUID) {
        let cible = colis.first(where: { $0.id == id })
        let wasDemo = cible?.estDemo ?? false
        let preuveASupprimer = cible?.preuveDepotFichier
        let podASupprimer = cible?.photoTransporteur?.fichierLocal
        if let preuveASupprimer {
            PreuveDepotStorage.supprimer(nomFichier: preuveASupprimer)
            preuvesRevision += 1
        }
        if let podASupprimer {
            PreuveDepotStorage.supprimer(nomFichier: podASupprimer)
            preuvesRevision += 1
        }
        colis.removeAll { $0.id == id }
        NotificationsManager.shared.annulerRappelRetrait(colisId: id)
        NotificationsManager.shared.annulerRappelRetractation(colisId: id)
        if !wasDemo {
            enregistrerTombstone(id)
        }
        sauvegarder()
        KargoHaptics.impact(.medium)
        Task {
            await LiveActivityManager.shared.desepingler(colisId: id.uuidString)
            if let preuveASupprimer, !wasDemo, serveurPersonnelActive {
                _ = try? await client.supprimerPreuveServeur(
                    baseURL: urlServeurActive ?? serveurURL,
                    nomFichier: preuveASupprimer
                )
            }
            if !wasDemo {
                await synchroniserMultiAppareils(silencieux: true)
            }
        }
    }

    func chargerDemos() {
        let demos = Colis.exemplesDemo()
        let anciensDemoIds = Set(colis.filter { $0.estDemo }.map { $0.id.uuidString })
        if !estModeTest {
            for ancien in colis where ancien.estDemo {
                if let pod = ancien.photoTransporteur?.fichierLocal {
                    PreuveDepotStorage.supprimer(nomFichier: pod)
                }
            }
        }
        var misAJour = colis.filter { !$0.estDemo }
        misAJour.insert(contentsOf: demos, at: 0)
        colis = misAJour
        if !estModeTest {
            assurerPhotoPODDemo()
            if !anciensDemoIds.isEmpty {
                Task { await LiveActivityManager.shared.desepinglerSiPresent(ids: anciensDemoIds) }
            }
            KargoHaptics.success()
            afficherBandeau("\(demos.count) colis de démonstration ajoutés.")
        }
        flusherSauvegarde()
    }

    func supprimerDemos(silencieux: Bool = false) {
        let demoIds = Set(colis.filter { $0.estDemo }.map { $0.id.uuidString })
        guard !demoIds.isEmpty else { return }
        if !estModeTest {
            for ancien in colis where ancien.estDemo {
                if let pod = ancien.photoTransporteur?.fichierLocal {
                    PreuveDepotStorage.supprimer(nomFichier: pod)
                }
            }
        }
        colis = colis.filter { !$0.estDemo }
        flusherSauvegarde()
        if !estModeTest {
            Task { await LiveActivityManager.shared.desepinglerSiPresent(ids: demoIds) }
        }
        if !silencieux {
            KargoHaptics.impact(.light)
            afficherBandeau("Colis de démonstration retirés.")
        }
    }

    /// Prépare une photo POD transporteur locale de démonstration pour le colis Chronopost démo (uniquement `estDemo == true`).
    private func assurerPhotoPODDemo() {
        guard !estModeTest,
              let idx = colis.firstIndex(where: { $0.estDemo && $0.transporteurId == "chronopost" }) else { return }
        if let existant = colis[idx].photoTransporteur?.fichierLocal, PreuveDepotStorage.existe(nomFichier: existant) {
            return
        }
        let cible = colis[idx]
        if let fichier = PreuveDepotStorage.creerPhotoPODDemo(
            colisId: cible.id,
            transporteur: cible.transporteur.nom,
            lieu: "Relais Pickup · 42 rue de Rennes, Paris",
            date: cible.derniereMaj
        ) {
            colis[idx].photoTransporteur = PreuvePhotoTransporteur(
                fichierLocal: fichier,
                urlDistante: nil,
                urlPortailOfficiel: DirectTrackingEngine.lienPreuveOfficielle(carrierId: cible.transporteurId, numero: cible.numeroSuivi),
                source: "Chronopost · Démo",
                dateCapture: cible.derniereMaj,
                legende: "Déposé au comptoir Relais Pickup · 42 rue de Rennes"
            )
            preuvesRevision += 1
        }
    }
}
