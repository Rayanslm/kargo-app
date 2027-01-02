import Foundation

struct WidgetColisItem: Codable, Hashable, Identifiable {
    let id: String
    let nom: String
    let transporteur: String
    let symbole: String
    let statutRaw: String
    let statutLibelle: String
    let progression: Double
    let lieu: String
    let eta: String
    var codeRetrait: String? = nil
    var relaisLatitude: Double? = nil
    var relaisLongitude: Double? = nil
    var relaisAdresse: String? = nil
    var etaIA: String? = nil
    var etaIAISO: String? = nil
    var confianceIA: Int? = nil
    var dateLimiteRetrait: Date? = nil
    var dernierEvenement: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, nom, transporteur, symbole, statutRaw, statutLibelle, progression, lieu, eta, codeRetrait, relaisLatitude, relaisLongitude, relaisAdresse, etaIA, etaIAISO, confianceIA, dateLimiteRetrait, dernierEvenement
    }

    /// Texte d'arrivée à afficher : prédiction IA prioritaire, sinon ETA transporteur.
    var etaAffichee: String { etaIA ?? eta }

    init(
        id: String,
        nom: String,
        transporteur: String,
        symbole: String,
        statutRaw: String,
        statutLibelle: String,
        progression: Double,
        lieu: String,
        eta: String,
        codeRetrait: String? = nil,
        relaisLatitude: Double? = nil,
        relaisLongitude: Double? = nil,
        relaisAdresse: String? = nil,
        etaIA: String? = nil,
        etaIAISO: String? = nil,
        confianceIA: Int? = nil,
        dateLimiteRetrait: Date? = nil,
        dernierEvenement: String? = nil
    ) {
        self.id = id
        self.nom = nom
        self.transporteur = transporteur
        self.symbole = symbole
        self.statutRaw = statutRaw
        self.statutLibelle = statutLibelle
        self.progression = progression
        self.lieu = lieu
        self.eta = eta
        self.codeRetrait = codeRetrait
        self.relaisLatitude = relaisLatitude
        self.relaisLongitude = relaisLongitude
        self.relaisAdresse = relaisAdresse
        self.etaIA = etaIA
        self.etaIAISO = etaIAISO
        self.confianceIA = confianceIA
        self.dateLimiteRetrait = dateLimiteRetrait
        self.dernierEvenement = dernierEvenement
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        nom = try c.decode(String.self, forKey: .nom)
        transporteur = try c.decode(String.self, forKey: .transporteur)
        symbole = try c.decode(String.self, forKey: .symbole)
        statutRaw = try c.decode(String.self, forKey: .statutRaw)
        statutLibelle = try c.decode(String.self, forKey: .statutLibelle)
        progression = try c.decode(Double.self, forKey: .progression)
        lieu = try c.decode(String.self, forKey: .lieu)
        eta = try c.decode(String.self, forKey: .eta)
        codeRetrait = try c.decodeIfPresent(String.self, forKey: .codeRetrait)
        relaisLatitude = try c.decodeIfPresent(Double.self, forKey: .relaisLatitude)
        relaisLongitude = try c.decodeIfPresent(Double.self, forKey: .relaisLongitude)
        relaisAdresse = try c.decodeIfPresent(String.self, forKey: .relaisAdresse)
        etaIA = try c.decodeIfPresent(String.self, forKey: .etaIA)
        etaIAISO = try c.decodeIfPresent(String.self, forKey: .etaIAISO)
        confianceIA = try c.decodeIfPresent(Int.self, forKey: .confianceIA)
        dateLimiteRetrait = try c.decodeIfPresent(Date.self, forKey: .dateLimiteRetrait)
        dernierEvenement = try c.decodeIfPresent(String.self, forKey: .dernierEvenement)
    }

    var statut: StatutColis {
        StatutColis(rawValue: statutRaw) ?? .inTransit
    }
}

enum KargoReglagesPartages {
    static let masquerPinVerrouilleKey = "kargo_masquer_pin_verrouille"
    static let apparenceKey = "kargo_apparence"
    static let liveActivityAutoJourKey = "kargo_live_activity_auto_jour_v1"
    static let syncGmailAutoKey = "kargo_sync_gmail_auto_v1"
    static let heroApercuColisActifsKey = "kargo_hero_apercu_colis_actifs_v1"

    static func defaultsAppGroup() -> UserDefaults? {
        guard let gid = WidgetSnapshot.appGroupActif() else { return nil }
        return UserDefaults(suiteName: gid)
    }

    static var masquerPinVerrouille: Bool {
        get {
            if let d = defaultsAppGroup(), d.object(forKey: masquerPinVerrouilleKey) != nil {
                return d.bool(forKey: masquerPinVerrouilleKey)
            }
            if UserDefaults.standard.object(forKey: masquerPinVerrouilleKey) != nil {
                return UserDefaults.standard.bool(forKey: masquerPinVerrouilleKey)
            }
            return true
        }
        set {
            UserDefaults.standard.set(newValue, forKey: masquerPinVerrouilleKey)
            defaultsAppGroup()?.set(newValue, forKey: masquerPinVerrouilleKey)
        }
    }

    /// Active automatiquement la Live Activity (carte + Dynamic Island) quand un colis arrive aujourd'hui.
    static var liveActivityAutoJourLivraison: Bool {
        get {
            if let d = defaultsAppGroup(), d.object(forKey: liveActivityAutoJourKey) != nil {
                return d.bool(forKey: liveActivityAutoJourKey)
            }
            if UserDefaults.standard.object(forKey: liveActivityAutoJourKey) != nil {
                return UserDefaults.standard.bool(forKey: liveActivityAutoJourKey)
            }
            return true
        }
        set {
            UserDefaults.standard.set(newValue, forKey: liveActivityAutoJourKey)
            defaultsAppGroup()?.set(newValue, forKey: liveActivityAutoJourKey)
        }
    }

    /// Synchronise discrètement Gmail à l'ouverture (espacé) et sur pull-to-refresh quand un compte est connecté.
    static var syncGmailAuto: Bool {
        get {
            if UserDefaults.standard.object(forKey: syncGmailAutoKey) != nil {
                return UserDefaults.standard.bool(forKey: syncGmailAutoKey)
            }
            return true
        }
        set {
            UserDefaults.standard.set(newValue, forKey: syncGmailAutoKey)
        }
    }
}

struct WidgetSnapshot: Codable {
    static let baseAppGroup = "group.com.rayanslm.kargo"
    static let key = "kargo_widget_snapshot_v1"

    let misAJour: Date
    let nbActifs: Int
    let nbEnLivraison: Int
    let nbLivres: Int
    let items: [WidgetColisItem]
    var retractationNom: String? = nil
    var retractationLimite: Date? = nil
    var masquerPinVerrouille: Bool = true
    var codeRetraitPrioritaire: WidgetColisItem? = nil

    enum CodingKeys: String, CodingKey {
        case misAJour, nbActifs, nbEnLivraison, nbLivres, items, retractationNom, retractationLimite, masquerPinVerrouille, codeRetraitPrioritaire
    }

    init(
        misAJour: Date,
        nbActifs: Int,
        nbEnLivraison: Int,
        nbLivres: Int,
        items: [WidgetColisItem],
        retractationNom: String? = nil,
        retractationLimite: Date? = nil,
        masquerPinVerrouille: Bool = true,
        codeRetraitPrioritaire: WidgetColisItem? = nil
    ) {
        self.misAJour = misAJour
        self.nbActifs = nbActifs
        self.nbEnLivraison = nbEnLivraison
        self.nbLivres = nbLivres
        self.items = items
        self.retractationNom = retractationNom
        self.retractationLimite = retractationLimite
        self.masquerPinVerrouille = masquerPinVerrouille
        self.codeRetraitPrioritaire = codeRetraitPrioritaire
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        misAJour = try c.decode(Date.self, forKey: .misAJour)
        nbActifs = try c.decode(Int.self, forKey: .nbActifs)
        nbEnLivraison = try c.decode(Int.self, forKey: .nbEnLivraison)
        nbLivres = try c.decode(Int.self, forKey: .nbLivres)
        items = try c.decode([WidgetColisItem].self, forKey: .items)
        retractationNom = try c.decodeIfPresent(String.self, forKey: .retractationNom)
        retractationLimite = try c.decodeIfPresent(Date.self, forKey: .retractationLimite)
        masquerPinVerrouille = try c.decodeIfPresent(Bool.self, forKey: .masquerPinVerrouille) ?? true
        codeRetraitPrioritaire = try c.decodeIfPresent(WidgetColisItem.self, forKey: .codeRetraitPrioritaire)
    }

    /// Construit les identifiants possibles en normalisant aussi le bundle de l'extension.
    /// SideStore peut ajouter le suffixe d'équipe après `.widget` :
    /// `com.rayanslm.kargo.widget.<suffixe>` doit alors résoudre le même groupe que l'app.
    static func candidatsAppGroup(bundleIdentifier bid: String?) -> [String] {
        var candidats: [String] = [baseAppGroup]
        guard let bid, !bid.isEmpty else { return candidats }

        var appBid = bid
        if appBid.hasPrefix("com.rayanslm.kargo.widget.") {
            appBid = appBid.replacingOccurrences(of: "com.rayanslm.kargo.widget.", with: "com.rayanslm.kargo.", options: [], range: appBid.startIndex..<appBid.endIndex)
        } else if appBid.hasSuffix(".widget") {
            appBid = String(appBid.dropLast(".widget".count))
        }

        let derive: [String] = ["group.\(appBid)"]
        for candidate in derive where !candidats.contains(candidate) {
            candidats.append(candidate)
        }
        if let range = appBid.range(of: "com.rayanslm.kargo.") {
            let suffix = String(appBid[range.upperBound...])
            if !suffix.isEmpty {
                let group = "\(baseAppGroup).\(suffix)"
                if !candidats.contains(group) { candidats.append(group) }
            }
        }
        let parts = appBid.split(separator: ".").map(String.init)
        if let last = parts.last, last != "kargo" {
            let group = "\(baseAppGroup).\(last)"
            if !candidats.contains(group) { candidats.append(group) }
        }
        return candidats
    }

    /// Résout dynamiquement l'App Group compatible SideStore (suffixe d'équipe ajouté lors de la re-signature).
    static func appGroupActif() -> String? {
        let fm = FileManager.default
        for gid in candidatsAppGroup(bundleIdentifier: Bundle.main.bundleIdentifier) {
            if fm.containerURL(forSecurityApplicationGroupIdentifier: gid) != nil {
                return gid
            }
        }
        return nil
    }

    private static func snapshotFileURL(for groupId: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId)?
            .appendingPathComponent("\(key).json")
    }

    static func sauvegarder(_ snapshot: WidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        if let gid = appGroupActif() {
            if let defaults = UserDefaults(suiteName: gid) {
                defaults.set(data, forKey: key)
            }
            if let fileURL = snapshotFileURL(for: gid) {
                try? data.write(to: fileURL, options: .atomic)
            }
        } else {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    var meilleurItemAvecCodeRetrait: WidgetColisItem? {
        if let item = codeRetraitPrioritaire,
           !(item.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            return item
        }
        return items.first {
            !($0.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
    }

    var meilleurItemPourItineraire: WidgetColisItem? {
        if let item = codeRetraitPrioritaire,
           (item.relaisLatitude != nil && item.relaisLongitude != nil)
            || !(item.relaisAdresse?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            return item
        }
        return items.first {
            ($0.relaisLatitude != nil && $0.relaisLongitude != nil)
                || !($0.relaisAdresse?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
    }

    static func charger() -> WidgetSnapshot {
        if let gid = appGroupActif() {
            if let fileURL = snapshotFileURL(for: gid),
               let data = try? Data(contentsOf: fileURL),
               let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) {
                return snap
            }
            if let defaults = UserDefaults(suiteName: gid),
               let data = defaults.data(forKey: key),
               let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) {
                return snap
            }
        }
        if let data = UserDefaults.standard.data(forKey: key),
           let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) {
            return snap
        }
        return WidgetSnapshot(
            misAJour: Date(),
            nbActifs: 0,
            nbEnLivraison: 0,
            nbLivres: 0,
            items: []
        )
    }
}
