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

    /// Cache en mémoire (colisId -> (signatureCoordonnees, nomFichier, version)) pour éviter les rendus MapKit redondants.
    private var cacheCartes: [String: (signature: String, fichier: String, version: Int)] = [:]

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
    var extensionWidgetInstallee: Bool {
        guard let plugInsURL = Bundle.main.builtInPlugInsURL else { return false }
        let items = (try? FileManager.default.contentsOfDirectory(at: plugInsURL, includingPropertiesForKeys: nil)) ?? []
        return items.contains { $0.pathExtension.lowercased() == "appex" }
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

    func epingler(_ colis: Colis, automatique: Bool = false) async -> String {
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

        // Génère ou réutilise la capture MapKit dans l'App Group avant de créer/mettre à jour la Live Activity.
        let carte = await preparerCarte(pour: colis)
        let state = Self.makeContentState(colis, carteFichier: carte?.fichier, carteVersion: carte?.version ?? 0)
        let content = ActivityContent(
            state: state,
            staleDate: Date().addingTimeInterval(4 * 3600),
            relevanceScore: colis.estLivraisonAujourdhui ? 100.0 : 65.0
        )

        // Si le même colis est déjà actif, mise à jour fluide en place (zéro flash ni collision chronod).
        if let existante = activitesVivantes.first(where: { $0.attributes.colisId == colis.id.uuidString }) {
            await existante.update(content)
            colisEpingleId = colis.id.uuidString
            dernierDiagnostic = nil
            if automatique {
                UserDefaults.standard.set(colis.id.uuidString, forKey: Self.autoColisIdKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.autoColisIdKey)
                KargoHaptics.success()
            }
            return "Live Activity actualisée avec la carte !"
        }

        // Ferme proprement les autres activités avant d'en demander une nouvelle.
        let autres = activitesVivantes
        if !autres.isEmpty {
            for act in autres {
                await act.end(nil, dismissalPolicy: .immediate)
            }
            try? await Task.sleep(for: .milliseconds(140))
        }

        let attrs = KargoActivityAttributes(
            colisId: Self.borner(colis.id.uuidString, max: 64),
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
                UserDefaults.standard.set(colis.id.uuidString, forKey: Self.autoColisIdKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.autoColisIdKey)
            }
            colisEpingleId = created.attributes.colisId
            dernierDiagnostic = nil
            if !automatique { KargoHaptics.success() }
            return "Colis épinglé avec sa carte sur l'écran verrouillé et la Dynamic Island !"
        } catch {
            let detail = Self.expliquerErreur(error)
            dernierDiagnostic = detail
            if !automatique { KargoHaptics.error() }
            return detail
        }
    }

    func desepingler(colisId: String) async {
        for act in Activity<KargoActivityAttributes>.activities where act.attributes.colisId == colisId {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        cacheCartes.removeValue(forKey: colisId)
        KargoLiveActivityMapStore.supprimerCarte(pour: colisId)
        rafraichirEtat()
        if colisEpingleId == nil {
            UserDefaults.standard.removeObject(forKey: Self.debutActivitiesKey)
            UserDefaults.standard.removeObject(forKey: Self.autoColisIdKey)
        }
    }

    func desepinglerSiPresent(ids: Set<String>) async {
        guard !ids.isEmpty else { return }
        for act in Activity<KargoActivityAttributes>.activities where ids.contains(act.attributes.colisId) {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        for id in ids {
            cacheCartes.removeValue(forKey: id)
            KargoLiveActivityMapStore.supprimerCarte(pour: id)
        }
        rafraichirEtat()
    }

    func mettreAJour(colis: Colis) async {
        if colis.statut == .delivered || colis.archive {
            await desepingler(colisId: colis.id.uuidString)
            return
        }
        let matching = activitesVivantes.filter { $0.attributes.colisId == colis.id.uuidString }
        guard !matching.isEmpty else { return }

        let carte = await preparerCarte(pour: colis)
        let state = Self.makeContentState(colis, carteFichier: carte?.fichier, carteVersion: carte?.version ?? 0)
        let content = ActivityContent(
            state: state,
            staleDate: Date().addingTimeInterval(4 * 3600),
            relevanceScore: colis.estLivraisonAujourdhui ? 100.0 : 65.0
        )
        for act in matching {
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
        if c.statut == .outForDelivery { s += 100 }
        if c.suiviLivreur?.coordonnee != nil { s += 50 }
        if c.suiviLivreur?.arretsRestants != nil { s += 20 }
        if c.coordonneeActuelle != nil { s += 15 }
        if c.aUnCodeRetrait { s += 10 }
        return s
    }

    // MARK: - Rendu carte & gestion cache

    private func preparerCarte(pour colis: Colis) async -> (fichier: String, version: Int)? {
        let id = colis.id.uuidString
        let sig = LiveActivityMapRenderer.signatureCoordonnees(pour: colis)
        if let cached = cacheCartes[id],
           cached.signature == sig,
           let url = KargoLiveActivityMapStore.urlCarte(nomFichier: cached.fichier),
           FileManager.default.fileExists(atPath: url.path) {
            return (cached.fichier, cached.version)
        }
        guard let fichier = await LiveActivityMapRenderer.genererCarte(pour: colis) else {
            return nil
        }
        let nextVer = UserDefaults.standard.integer(forKey: Self.carteVersionKey) + 1
        UserDefaults.standard.set(nextVer, forKey: Self.carteVersionKey)
        cacheCartes[id] = (sig, fichier, nextVer)
        return (fichier, nextVer)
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
        carteVersion: Int = 0
    ) -> KargoActivityAttributes.ContentState {
        let prog = colis.progression.isFinite ? min(max(colis.progression, 0.0), 1.0) : 0.0
        let dernierTitre = colis.etapes.sorted { $0.date > $1.date }.first?.titre
        let etaAffichage = colis.suiviLivreur?.creneau
            ?? colis.compteAReboursETA
            ?? colis.etaTexte
            ?? ""
        return KargoActivityAttributes.ContentState(
            nom: borner(colis.nom, max: 64),
            transporteurNom: borner(colis.transporteur.nom, max: 36),
            symbole: borner(colis.transporteur.symbole, max: 36),
            statutRaw: colis.statut.rawValue,
            statutLibelle: borner(colis.statut.libelle, max: 28),
            progression: prog,
            lieuActuel: borner(colis.lieuExactAffiche, max: 96),
            etaTexte: borner(etaAffichage, max: 40),
            derniereMaj: colis.derniereMaj,
            codeRetrait: KargoReglagesPartages.masquerPinVerrouille ? nil : bornerOpt(colis.codeRetrait, max: 20),
            etaIA: bornerOpt(HistoriquePredictionsIA.suivi(colis.id)?.dernierLibelle, max: 40),
            dernierEvenement: bornerOpt(dernierTitre, max: 80),
            carteFichier: bornerOpt(carteFichier, max: 80),
            carteVersion: carteVersion,
            estLivraisonAujourdhui: colis.estLivraisonAujourdhui,
            arretsRestants: colis.suiviLivreur?.arretsRestants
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
