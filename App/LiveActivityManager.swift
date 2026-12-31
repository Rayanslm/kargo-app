import Observation
import ActivityKit
import Foundation

@MainActor
@Observable
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    var colisEpingleId: String?
    var dernierDiagnostic: String?

    private static let debutActivitiesKey = "kargo_live_activity_started_v1"
    private static let autoColisIdKey = "kargo_live_activity_auto_colis_v1"
    private static let ignoresDuJourKey = "kargo_live_activity_dismissed_day_v1"
    private static let carteVersionKey = "kargo_live_activity_map_ver_v1"
    nonisolated static let limiteActivitesSimultanees = 3

    nonisolated static func relevanceScore(pour colis: Colis) -> Double {
        if colis.aUnCodeRetrait || colis.estDisponibleRetrait { return 120.0 }
        return colis.estLivraisonAujourdhui ? 100.0 : 65.0
    }
    nonisolated static func staleDate(maintenant: Date = Date()) -> Date {
        maintenant.addingTimeInterval(4 * 3600)
    }
    nonisolated static func peutAjouterLiveActivity(nombreActives: Int) -> Bool {
        nombreActives >= 0 && nombreActives < limiteActivitesSimultanees
    }

    nonisolated static func peutAjouterLiveActivity(nombreActives: Int, nombreEnCreation: Int) -> Bool {
        nombreActives >= 0 && nombreEnCreation >= 0
            && nombreActives + nombreEnCreation < limiteActivitesSimultanees
    }

    /// Cache en mémoire (colisId -> (signatureCoordonnees, fichierLockScreen, fichierDynamicIsland, version)) pour éviter les rendus MapKit redondants.
    private var cacheCartes: [String: (signature: String, lockScreen: String, dynamicIsland: String?, version: Int)] = [:]
    private var creationsEnCours = Set<String>()

    /// Jeton de génération monotone (global + par colis) pour empêcher toute opération asynchrone périmée
    /// (rendu MapKit, sleep, update) de recréer ou réécrire une Live Activity après un désépinglage / archivage.
    struct JetonOperation: Equatable {
        let colisId: String
        let generationColis: UInt64
        let generationGlobale: UInt64
    }

    private var generationGlobale: UInt64 = 0
    private var generationParColis: [String: UInt64] = [:]

    @discardableResult
    func demarrerOperation(colisId: String) -> JetonOperation {
        generationGlobale &+= 1
        let nextColis = (generationParColis[colisId] ?? 0) &+ 1
        generationParColis[colisId] = nextColis
        return JetonOperation(colisId: colisId, generationColis: nextColis, generationGlobale: generationGlobale)
    }

    @discardableResult
    func invaliderOperation(colisId: String) -> UInt64 {
        generationGlobale &+= 1
        let nextColis = (generationParColis[colisId] ?? 0) &+ 1
        generationParColis[colisId] = nextColis
        return nextColis
    }

    func estOperationCourante(_ jeton: JetonOperation, verifierGlobale: Bool = true) -> Bool {
        guard generationParColis[jeton.colisId] == jeton.generationColis else { return false }
        if verifierGlobale && generationGlobale != jeton.generationGlobale { return false }
        return true
    }

    private init() {
        rafraichirEtat()
    }

    /// Activités réellement vivantes (exclut les activités `.dismissed` / `.ended` encore dans le tableau système).
    private var activitesVivantes: [Activity<KargoActivityAttributes>] {
        Activity<KargoActivityAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }
    }

    /// Vérifie si l'extension `KargoWidget.appex` est présente dans le bundle (peut être retirée par SideStore si "Remove App Extensions" a été choisi).
    nonisolated static func contientExtensionWidget(_ extensions: [URL]) -> Bool {
        extensions.contains {
            $0.lastPathComponent.caseInsensitiveCompare("KargoWidget.appex") == .orderedSame
        }
    }

    var extensionWidgetInstallee: Bool {
        guard let plugInsURL = Bundle.main.builtInPlugInsURL else { return false }
        let items = (try? FileManager.default.contentsOfDirectory(at: plugInsURL, includingPropertiesForKeys: nil)) ?? []
        return Self.contientExtensionWidget(items)
    }

    var estAutoriseeParSysteme: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    var messageStatutDiagnostic: String? {
        if !extensionWidgetInstallee {
            return "Extension KargoWidget absente : réinstalle Kargo dans SideStore en choisissant « Keep App Extensions »."
        }
        if !estAutoriseeParSysteme {
            return "Active « Activités en direct » dans Réglages iOS › Kargo."
        }
        return dernierDiagnostic
    }

    func rafraichirEtat() {
        colisEpingleId = activitesVivantes.first?.attributes.colisId
    }

    func estEpingle(_ colis: Colis) -> Bool {
        activitesVivantes.contains { $0.attributes.colisId == colis.id.uuidString }
    }

    func basculer(_ colis: Colis) async -> String {
        KargoHaptics.impact(.medium)
        if estEpingle(colis) {
            marquerIgnoreAujourdhui(colisId: colis.id.uuidString)
            await desepingler(colisId: colis.id.uuidString)
            return "Live Activity retirée."
        } else {
            retirerIgnoreAujourdhui(colisId: colis.id.uuidString)
            return await epingler(colis, automatique: false)
        }
    }

    func epingler(_ colis: Colis, automatique: Bool = false, preparerCarte: Bool = true) async -> String {
        guard extensionWidgetInstallee else {
            let msg = "Extension KargoWidget absente : dans SideStore, réinstalle Kargo avec « Keep App Extensions »."
            dernierDiagnostic = msg
            if !automatique { KargoHaptics.error() }
            return msg
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            let msg = "Active les Activités en direct dans Réglages iOS › Kargo."
            dernierDiagnostic = msg
            if !automatique { KargoHaptics.error() }
            return msg
        }

        let colisId = colis.id.uuidString
        let dejaActive = activitesVivantes.contains { $0.attributes.colisId == colisId }
        if !dejaActive {
            guard !creationsEnCours.contains(colisId) else {
                return "Création de la Live Activity déjà en cours pour ce colis."
            }
            guard Self.peutAjouterLiveActivity(nombreActives: activitesVivantes.count, nombreEnCreation: creationsEnCours.count) else {
                let msg = "Trois Live Activities sont déjà actives ou en cours de création. Retire-en une avant d’en épingler une autre."
                dernierDiagnostic = msg
                if !automatique { KargoHaptics.error() }
                return msg
            }
            creationsEnCours.insert(colisId)
        }
        defer { creationsEnCours.remove(colisId) }
        let jeton = demarrerOperation(colisId: colisId)

        // Génère ou réutilise les captures MapKit (Lock Screen 390x140 + Dynamic Island 390x90) dans l'App Group.
        // Les captures UI de la Dynamic Island n'ont pas besoin de la carte MapKit :
        // démarrer immédiatement l'activité permet de tester le rendu système sans attendre le snapshot.
        let cartes = preparerCarte
            ? await preparerCartes(pour: colis, jeton: jeton, verifierGlobale: true)
            : nil
        guard estOperationCourante(jeton, verifierGlobale: true) else {
            return "Live Activity annulée."
        }

        let state = Self.makeContentState(
            colis,
            carteFichier: cartes?.lockScreen,
            carteFichierDynamicIsland: cartes?.dynamicIsland,
            carteVersion: cartes?.version ?? 0
        )
        let content = ActivityContent(
            state: state,
            staleDate: Self.staleDate(),
            relevanceScore: Self.relevanceScore(pour: colis)
        )

        // Si le même colis est déjà actif, mise à jour fluide en place (zéro flash ni collision chronod).
        if let existante = activitesVivantes.first(where: { $0.attributes.colisId == colisId }) {
            await existante.update(content)
            guard estOperationCourante(jeton, verifierGlobale: true) else {
                return "Live Activity annulée."
            }
            colisEpingleId = colisId
            dernierDiagnostic = nil
            if automatique {
                UserDefaults.standard.set(colisId, forKey: Self.autoColisIdKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.autoColisIdKey)
                KargoHaptics.success()
            }
            return "Live Activity actualisée avec la carte !"
        }

        // Conserve les activités déjà actives : iOS peut afficher jusqu'à trois
        // suivis Kargo simultanés. Ne remplace jamais silencieusement un autre colis.
        let activitesExistantes = activitesVivantes
        guard Self.peutAjouterLiveActivity(nombreActives: activitesExistantes.count) else {
            let msg = "Trois Live Activities sont déjà actives. Retire-en une avant d’en épingler une autre."
            dernierDiagnostic = msg
            if !automatique { KargoHaptics.error() }
            return msg
        }

        guard estOperationCourante(jeton, verifierGlobale: true) else {
            return "Live Activity annulée."
        }

        let attrs = KargoActivityAttributes(
            colisId: Self.borner(colisId, max: 64),
            marchand: Self.borner(colis.marchand, max: 60),
            numeroSuivi: Self.borner(colis.numeroSuivi, max: 48)
        )
        do {
            let created = try Activity.request(
                attributes: attrs,
                content: content,
                pushType: nil
            )
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.debutActivitiesKey)
            if automatique {
                UserDefaults.standard.set(colisId, forKey: Self.autoColisIdKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.autoColisIdKey)
            }
            colisEpingleId = created.attributes.colisId
            dernierDiagnostic = nil
            if !automatique { KargoHaptics.success() }
            return "Colis épinglé avec sa carte sur l'écran verrouillé et la Dynamic Island !"
        } catch {
            guard estOperationCourante(jeton, verifierGlobale: true) else {
                return "Live Activity annulée."
            }
            let detail = Self.expliquerErreur(error)
            dernierDiagnostic = detail
            if !automatique { KargoHaptics.error() }
            return detail
        }
    }

    func desepingler(colisId: String) async {
        let gen = invaliderOperation(colisId: colisId)
        cacheCartes.removeValue(forKey: colisId)
        for act in Activity<KargoActivityAttributes>.activities where act.attributes.colisId == colisId {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        if generationParColis[colisId] == gen {
            cacheCartes.removeValue(forKey: colisId)
            KargoLiveActivityMapStore.supprimerCarte(pour: colisId)
        }
        rafraichirEtat()
        if colisEpingleId == nil {
            UserDefaults.standard.removeObject(forKey: Self.debutActivitiesKey)
            UserDefaults.standard.removeObject(forKey: Self.autoColisIdKey)
        }
    }

    func desepinglerSiPresent(ids: Set<String>) async {
        guard !ids.isEmpty else { return }
        var gens: [String: UInt64] = [:]
        for id in ids {
            gens[id] = invaliderOperation(colisId: id)
            cacheCartes.removeValue(forKey: id)
        }
        for act in Activity<KargoActivityAttributes>.activities where ids.contains(act.attributes.colisId) {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        for id in ids {
            if generationParColis[id] == gens[id] {
                cacheCartes.removeValue(forKey: id)
                KargoLiveActivityMapStore.supprimerCarte(pour: id)
            }
        }
        rafraichirEtat()
    }

    func mettreAJour(colis: Colis) async {
        let colisId = colis.id.uuidString
        if colis.statutEffectif == .delivered || colis.archive {
            await desepingler(colisId: colisId)
            return
        }
        let matching = activitesVivantes.filter { $0.attributes.colisId == colisId }
        guard !matching.isEmpty else { return }

        let nextGen = (generationParColis[colisId] ?? 0) &+ 1
        generationParColis[colisId] = nextGen
        let jeton = JetonOperation(colisId: colisId, generationColis: nextGen, generationGlobale: generationGlobale)

        let cartes = await preparerCartes(pour: colis, jeton: jeton, verifierGlobale: false)
        guard estOperationCourante(jeton, verifierGlobale: false) else { return }

        let vivantesApresRendu = activitesVivantes.filter { $0.attributes.colisId == colisId }
        guard !vivantesApresRendu.isEmpty else { return }

        let state = Self.makeContentState(
            colis,
            carteFichier: cartes?.lockScreen,
            carteFichierDynamicIsland: cartes?.dynamicIsland,
            carteVersion: cartes?.version ?? 0
        )
        let content = ActivityContent(
            state: state,
            staleDate: Self.staleDate(),
            relevanceScore: Self.relevanceScore(pour: colis)
        )
        for act in vivantesApresRendu {
            guard estOperationCourante(jeton, verifierGlobale: false) else { return }
            await act.update(content)
        }
        rafraichirEtat()
    }

    func rafraichirToutes(colis liste: [Colis]) async {
        for act in activitesVivantes {
            guard let c = liste.first(where: { $0.id.uuidString == act.attributes.colisId }) else {
                await act.end(nil, dismissalPolicy: .immediate)
                continue
            }
            await mettreAJour(colis: c)
        }
        let garder = Set(activitesVivantes.map { $0.attributes.colisId })
        KargoLiveActivityMapStore.nettoyerCartesObsoletes(garderIds: garder)
        rafraichirEtat()
    }

    /// Synchronisation intelligente : met à jour/clôt les Live Activities existantes, et démarre
    /// automatiquement la Live Activity (avec carte) quand un colis est prévu en livraison aujourd'hui.
    func synchroniserAutoActivation(colis liste: [Colis]) async {
        guard !KargoRuntime.estModeUITest else { return }
        await rafraichirToutes(colis: liste)

        guard KargoReglagesPartages.liveActivityAutoJourLivraison else { return }
        guard extensionWidgetInstallee && estAutoriseeParSysteme else { return }

        guard let cible = Self.meilleurColisPourAutoActivation(dans: liste) else {
            return
        }
        if estIgnoreAujourdhui(colisId: cible.id.uuidString) {
            return
        }

        let actives = activitesVivantes
        if let courante = actives.first {
            // Si l'utilisateur a épinglé un autre colis manuellement, on ne l'écrase pas.
            if courante.attributes.colisId == cible.id.uuidString {
                await mettreAJour(colis: cible)
                return
            }
            let autoId = UserDefaults.standard.string(forKey: Self.autoColisIdKey)
            if autoId != courante.attributes.colisId {
                return
            }
        }

        _ = await epingler(cible, automatique: true)
    }

    /// Sélectionne le meilleur colis actif livré aujourd'hui (privilégie les colis réels, en livraison, avec suivi livreur).
    static func meilleurColisPourAutoActivation(
        dans liste: [Colis],
        maintenant: Date = Date(),
        calendar: Calendar = .current
    ) -> Colis? {
        let eligibles = liste.filter { $0.estLivraisonAujourdhui(maintenant: maintenant, calendar: calendar) }
        guard !eligibles.isEmpty else { return nil }
        let reels = eligibles.filter { !$0.estDemo }
        let pool = reels.isEmpty ? eligibles : reels

        return pool.sorted { a, b in
            let scoreA = scorePrioriteAuto(a)
            let scoreB = scorePrioriteAuto(b)
            if scoreA != scoreB { return scoreA > scoreB }
            return a.derniereMaj > b.derniereMaj
        }.first
    }

    private static func scorePrioriteAuto(_ c: Colis) -> Int {
        var s = 0
        if c.statutEffectif == .outForDelivery { s += 100 }
        if c.afficheSuiviLivreur && c.suiviLivreur?.coordonnee != nil { s += 50 }
        if c.afficheSuiviLivreur && c.suiviLivreur?.arretsRestants != nil { s += 20 }
        if c.coordonneeActuelle != nil { s += 15 }
        if c.aUnCodeRetrait { s += 10 }
        return s
    }

    // MARK: - Rendu carte & gestion cache

    private func preparerCartes(
        pour colis: Colis,
        jeton: JetonOperation,
        verifierGlobale: Bool
    ) async -> (lockScreen: String, dynamicIsland: String?, version: Int)? {
        let id = colis.id.uuidString
        let sig = LiveActivityMapRenderer.signatureCoordonnees(pour: colis)
        if let cached = cacheCartes[id],
           cached.signature == sig,
           let urlLS = KargoLiveActivityMapStore.urlCarte(nomFichier: cached.lockScreen),
           FileManager.default.fileExists(atPath: urlLS.path) {
            return (cached.lockScreen, cached.dynamicIsland, cached.version)
        }
        guard let rendues = await LiveActivityMapRenderer.genererCartes(pour: colis) else {
            return nil
        }
        guard estOperationCourante(jeton, verifierGlobale: verifierGlobale) else {
            if !activitesVivantes.contains(where: { $0.attributes.colisId == id }) {
                KargoLiveActivityMapStore.supprimerCarte(pour: id)
            }
            return nil
        }
        let nextVer = UserDefaults.standard.integer(forKey: Self.carteVersionKey) + 1
        UserDefaults.standard.set(nextVer, forKey: Self.carteVersionKey)
        cacheCartes[id] = (sig, rendues.lockScreen, rendues.dynamicIsland, nextVer)
        return (rendues.lockScreen, rendues.dynamicIsland, nextVer)
    }

    // MARK: - Respect de la fermeture manuelle du jour

    private static func cleJourActuel() -> String {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: Date())
    }

    private func marquerIgnoreAujourdhui(colisId: String) {
        let today = Self.cleJourActuel()
        var dict = (UserDefaults.standard.dictionary(forKey: Self.ignoresDuJourKey) as? [String: [String]]) ?? [:]
        var ids = Set(dict[today] ?? [])
        ids.insert(colisId)
        UserDefaults.standard.set([today: Array(ids)], forKey: Self.ignoresDuJourKey)
    }

    private func retirerIgnoreAujourdhui(colisId: String) {
        let today = Self.cleJourActuel()
        guard var dict = UserDefaults.standard.dictionary(forKey: Self.ignoresDuJourKey) as? [String: [String]],
              var ids = dict[today] else { return }
        ids.removeAll { $0 == colisId }
        dict[today] = ids
        UserDefaults.standard.set(dict, forKey: Self.ignoresDuJourKey)
    }

    private func estIgnoreAujourdhui(colisId: String) -> Bool {
        let today = Self.cleJourActuel()
        guard let dict = UserDefaults.standard.dictionary(forKey: Self.ignoresDuJourKey) as? [String: [String]],
              let ids = dict[today] else { return false }
        return ids.contains(colisId)
    }

    // MARK: - Construction ContentState (< 4 Ko garanti) & diagnostics

    private static func borner(_ s: String, max: Int) -> String {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > max else { return trimmed }
        return String(trimmed.prefix(max))
    }

    private static func bornerOpt(_ s: String?, max: Int) -> String? {
        guard let s else { return nil }
        let b = borner(s, max: max)
        return b.isEmpty ? nil : b
    }

    static func makeContentState(
        _ colis: Colis,
        carteFichier: String? = nil,
        carteFichierDynamicIsland: String? = nil,
        carteVersion: Int = 0
    ) -> KargoActivityAttributes.ContentState {
        let prog = colis.progression.isFinite ? min(max(colis.progression, 0.0), 1.0) : 0.0
        let dernierTitre = colis.etapes.sorted { $0.date > $1.date }.first?.titre
        // Le libellé de retrait est affiché séparément dans la zone détaillée.
        // La Dynamic Island compacte doit conserver une information courte et temporelle.
        let etaAffichage = colis.estDisponibleRetrait
            ? "Disponible"
            : (colis.suiviLivreur?.creneau ?? colis.compteAReboursETA ?? colis.etaTexte ?? "")
        return KargoActivityAttributes.ContentState(
            nom: borner(colis.nom, max: 64),
            transporteurNom: borner(colis.transporteur.nom, max: 36),
            transporteurId: borner(colis.transporteur.id, max: 40),
            symbole: borner(colis.transporteur.symbole, max: 36),
            statutRaw: colis.statutEffectif.rawValue,
            statutLibelle: borner(colis.statutEffectif.libelle, max: 28),
            progression: prog,
            lieuActuel: borner(colis.lieuExactAffiche, max: 96),
            etaTexte: borner(etaAffichage, max: 40),
            derniereMaj: colis.derniereMaj,
            codeRetrait: bornerOpt(colis.codeRetrait, max: 20),
            etaIA: colis.affichePredictionLivraison ? bornerOpt(HistoriquePredictionsIA.suivi(colis.id)?.dernierLibelle, max: 40) : nil,
            dernierEvenement: bornerOpt(dernierTitre, max: 80),
            carteFichier: bornerOpt(carteFichier, max: 80),
            carteFichierDynamicIsland: bornerOpt(carteFichierDynamicIsland, max: 80),
            carteVersion: carteVersion,
            estLivraisonAujourdhui: colis.estLivraisonAujourdhui,
            arretsRestants: colis.afficheSuiviLivreur ? colis.suiviLivreur?.arretsRestants : nil,
            modeTransportLibelle: colis.modeTransportCarte?.libelle,
            modeTransportSymbole: colis.modeTransportCarte?.symbole,
            modeRetraitLibelle: colis.libelleDestinationLiveActivity,
            accentTheme: KargoAccent.monochrome.rawValue,
            pickupDeadline: colis.dateLimiteRetrait?.formatted(date: .abbreviated, time: .omitted),
            hidePinOnLockScreen: KargoReglagesPartages.masquerPinVerrouille,
            isReadyForPickup: colis.estDisponibleRetrait
        )
    }

    private static func expliquerErreur(_ error: Error) -> String {
        if let authErr = error as? ActivityAuthorizationError {
            switch authErr {
            case .denied:
                return "Active les Activités en direct dans Réglages iOS › Kargo."
            case .globalMaximumExceeded:
                return "Trop d'Activités en direct ouvertes sur l'iPhone — fermes-en une puis réessaie."
            case .targetMaximumExceeded:
                return "Une Live Activity Kargo est déjà en cours — réessaie dans un instant."
            case .unsupportedTarget:
                return "Extension KargoWidget non reconnue : réinstalle Kargo dans SideStore avec « Keep App Extensions »."
            case .visibility:
                return "Ouvre Kargo au premier plan pour démarrer la Live Activity."
            case .attributesTooLarge:
                return "Données de la Live Activity trop volumineuses."
            @unknown default:
                return "Live Activity impossible : \(authErr.localizedDescription)"
            }
        }
        return "Live Activity impossible : \(error.localizedDescription)"
    }
}
