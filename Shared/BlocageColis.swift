import Foundation

enum MotifBlocageColis: String, Codable, Hashable {
    case douane
    case sansMouvement
}

struct AlerteBlocageColis: Hashable {
    let motif: MotifBlocageColis
    let episodeKey: String
    let dateDebut: Date
    let dateDerniereEtape: Date
    let lieuDerniereEtape: String
    let titreDerniereEtape: String
    let joursBloque: Int

    var symbole: String {
        switch motif {
        case .douane: return "building.columns.fill"
        case .sansMouvement: return "clock.badge.exclamationmark.fill"
        }
    }

    var texteCarte: String {
        switch motif {
        case .douane:
            if joursBloque >= 2 { return "En douane depuis \(joursBloque) jours" }
            if joursBloque == 1 { return "En douane depuis 1 jour" }
            return "En douane"
        case .sansMouvement:
            return "Sans mouvement depuis \(max(3, joursBloque)) jours"
        }
    }

    var titreBandeau: String {
        switch motif {
        case .douane:
            return "Colis en douane"
        case .sansMouvement:
            return "Aucun mouvement depuis \(max(3, joursBloque)) jours"
        }
    }

    var dateDerniereEtapeFormatee: String {
        Self.formatterDateCourte.string(from: dateDerniereEtape)
    }

    var descriptionBandeau: String {
        switch motif {
        case .douane:
            return "Vérifie sur le suivi officiel si un document ou un paiement est demandé."
        case .sansMouvement:
            let dateStr = dateDerniereEtapeFormatee
            let lieu = lieuDerniereEtape.trimmingCharacters(in: .whitespacesAndNewlines)
            if lieu.isEmpty {
                return "Dernière étape le \(dateStr). Consulte le suivi ou contacte le vendeur."
            }
            return "Dernière étape : \(lieu), le \(dateStr). Consulte le suivi ou contacte le vendeur."
        }
    }

    func messageVendeur(numeroSuivi: String) -> String {
        "Bonjour, mon colis \(numeroSuivi) n'a pas bougé depuis le \(dateDerniereEtapeFormatee). Pouvez-vous vérifier auprès du transporteur ? Merci."
    }

    func notificationContenu(nomColis: String) -> (titre: String, corps: String) {
        let nom = nomColis.trimmingCharacters(in: .whitespacesAndNewlines)
        let nomAffiche = nom.isEmpty ? "Ton colis" : nom
        switch motif {
        case .douane:
            return (
                "Colis en douane",
                "\(nomAffiche) est en douane. Vérifie si une démarche est demandée."
            )
        case .sansMouvement:
            return (
                "Colis sans mouvement",
                "\(nomAffiche) n'a pas bougé depuis \(max(3, joursBloque)) jours."
            )
        }
    }

    private static let formatterDateCourte: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "fr_FR")
        df.dateFormat = "d MMMM"
        return df
    }()
}

enum BlocageColis {
    /// Seuil d'alerte passage en douane (en heures). 0 = alerte dès l'entrée en douane.
    static let seuilDouaneHeures: Double = 0
    /// Seuil d'alerte sans mouvement (en heures) depuis la dernière étape transporteur valide.
    static let seuilSansMouvementHeures: Double = 72

    /// Toute date antérieure au 1er janvier 2000 (ex. Date.distantPast ou epoch 0) est considérée invalide.
    private static let dateMinimaleValide = Date(timeIntervalSince1970: 946_684_800)

    private static let marqueursSortieDouane: [String] = [
        // Français
        "dedouane",
        "dedouanement termine",
        "dedouanement effectue",
        "dedouanement acheve",
        "dedouanement reussi",
        "dedouanement import termine",
        "dedouanement export termine",
        "libere par la douane",
        "libere de douane",
        "liberee par la douane",
        "liberee de douane",
        "sorti de douane",
        "sortie de douane",
        "quitte la douane",
        "valide par la douane",
        "passe la douane",
        "passage en douane termine",
        "controle douanier termine",
        // Anglais
        "customs cleared",
        "cleared customs",
        "cleared import customs",
        "cleared export customs",
        "customs clearance completed",
        "customs clearance complete",
        "import customs clearance completed",
        "export customs clearance completed",
        "released from customs",
        "released by customs",
        "customs released",
        "customs release",
        "passed customs",
        "out of customs",
    ]

    private static let marqueursRetenueDouane: [String] = [
        // Français
        "retenu en douane",
        "retenue en douane",
        "retenu par la douane",
        "retenue par la douane",
        "bloque en douane",
        "bloquee en douane",
        "blocage douane",
        "blocage douanier",
        "en attente de dedouanement",
        "attente de dedouanement",
        "controle douanier",
        "inspection douaniere",
        "verification douaniere",
        "droits de douane",
        "frais de douane",
        "taxes douanieres",
        "documents douaniers",
        "justificatif douanier",
        "incident douanier",
        "saisi par la douane",
        "dedouanement bloque",
        "dedouanement en attente",
        "retenue douaniere",
        "en douane",
        "presentation en douane",
        "presente en douane",
        "formalites douanieres",
        // Anglais
        "held in customs",
        "held by customs",
        "held at customs",
        "customs hold",
        "stuck in customs",
        "detained by customs",
        "detained at customs",
        "awaiting customs",
        "pending customs",
        "customs inspection",
        "customs examination",
        "customs delay",
        "delayed in customs",
        "delayed at customs",
        "customs duty",
        "customs fee",
        "customs documents",
        "customs exception",
        "clearance delay",
        "retained by customs",
        "seized by customs",
        "in customs",
        "customs clearance delay",
    ]

    private static let marqueursPretRetrait: [String] = [
        "disponible en point relais",
        "disponible au point relais",
        "pret pour le retrait",
        "pret au retrait",
        "en attente de retrait",
        "mis a disposition",
        "disponible en relais",
        "disponible dans votre relais",
        "disponible en locker",
        "disponible en consigne",
        "ready for pickup",
        "available for pickup",
        "awaiting collection",
        "ready for collection",
        "waiting for pickup",
    ]

    static func normaliser(_ texte: String) -> String {
        let folded = texte.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        return folded
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func texteEtape(_ etape: EtapeColis) -> String {
        normaliser([etape.titre, etape.detail, etape.lieu].joined(separator: " "))
    }

    static func estSortieDouane(_ texte: String) -> Bool {
        let norm = normaliser(texte)
        return marqueursSortieDouane.contains { norm.contains($0) }
    }

    static func estRetenueDouane(_ texte: String) -> Bool {
        let norm = normaliser(texte)
        guard !norm.isEmpty else { return false }
        if marqueursSortieDouane.contains(where: { norm.contains($0) }) {
            return false
        }
        return marqueursRetenueDouane.contains { norm.contains($0) }
    }

    static func estPretPourRetrait(_ colis: Colis, derniereEtape: EtapeColis) -> Bool {
        if colis.aUnCodeRetrait { return true }
        if colis.statut == .outForDelivery && colis.estEnPointRelais { return true }
        let txt = texteEtape(derniereEtape)
        return marqueursPretRetrait.contains { txt.contains($0) }
    }

    static func detecter(
        colis: Colis,
        now: Date = Date(),
        autoriserSansMouvement: Bool = true,
        exclureDemo: Bool = false
    ) -> AlerteBlocageColis? {
        if exclureDemo && colis.estDemo { return nil }
        if colis.archive { return nil }
        if colis.statut == .delivered || colis.statut == .ordered { return nil }

        let etapesValides = colis.etapes
            .filter { $0.date >= dateMinimaleValide }
            .sorted { $0.date > $1.date }

        guard let derniere = etapesValides.first else { return nil }
        if estPretPourRetrait(colis, derniereEtape: derniere) { return nil }

        let lieuAffiche = derniere.lieu.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? colis.lieuActuel.trimmingCharacters(in: .whitespacesAndNewlines)
            : derniere.lieu.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Priorité au passage en douane
        if estRetenueDouane(texteEtape(derniere)) {
            var dateEntree = derniere.date
            for etape in etapesValides.dropFirst() {
                if estRetenueDouane(texteEtape(etape)) {
                    dateEntree = etape.date
                } else {
                    break
                }
            }
            let ageSecondes = max(0, now.timeIntervalSince(dateEntree))
            if ageSecondes >= seuilDouaneHeures * 3600 {
                return AlerteBlocageColis(
                    motif: .douane,
                    episodeKey: "douane",
                    dateDebut: dateEntree,
                    dateDerniereEtape: derniere.date,
                    lieuDerniereEtape: lieuAffiche,
                    titreDerniereEtape: derniere.titre,
                    joursBloque: Int(ageSecondes / 86_400)
                )
            }
            return nil
        }

        // 2. Sans mouvement >= 72 h depuis la dernière étape transporteur valide
        guard autoriserSansMouvement else { return nil }
        let ageSecondes = max(0, now.timeIntervalSince(derniere.date))
        if ageSecondes >= seuilSansMouvementHeures * 3600 {
            let ts = Int(derniere.date.timeIntervalSince1970)
            return AlerteBlocageColis(
                motif: .sansMouvement,
                episodeKey: "stagnation|\(ts)",
                dateDebut: derniere.date,
                dateDerniereEtape: derniere.date,
                lieuDerniereEtape: lieuAffiche,
                titreDerniereEtape: derniere.titre,
                joursBloque: max(3, Int(ageSecondes / 86_400))
            )
        }

        return nil
    }
}

/// Suivi d'épisodes pur et testable pour éviter toute notification en double et réarmer proprement.
struct BlocageNotificationTracker {
    var episodesNotifies: [String: String]

    init(episodesNotifies: [String: String] = [:]) {
        self.episodesNotifies = episodesNotifies
    }

    mutating func evaluer(
        colis liste: [Colis],
        now: Date = Date(),
        douaneActive: Bool = true,
        sansMouvementActif: Bool = true,
        synchroReussie: Bool = true
    ) -> [(colis: Colis, alerte: AlerteBlocageColis)] {
        var aNotifier: [(Colis, AlerteBlocageColis)] = []
        let idsActuels = Set(liste.map { $0.id.uuidString })

        for colis in liste {
            let key = colis.id.uuidString
            if colis.estDemo { continue }

            let alerte = BlocageColis.detecter(
                colis: colis,
                now: now,
                autoriserSansMouvement: synchroReussie,
                exclureDemo: true
            )

            guard let alerte else {
                // Réarmement : ne pas effacer une stagnation mémorisée si la dernière synchro a échoué
                if let prev = episodesNotifies[key] {
                    if synchroReussie || prev == "douane" {
                        episodesNotifies.removeValue(forKey: key)
                    }
                }
                continue
            }

            let reglageActif: Bool = switch alerte.motif {
            case .douane: douaneActive
            case .sansMouvement: sansMouvementActif
            }
            guard reglageActif else { continue }

            if colis.episodeBlocageNotifie == alerte.episodeKey {
                episodesNotifies[key] = alerte.episodeKey
                continue
            }

            if episodesNotifies[key] != alerte.episodeKey {
                episodesNotifies[key] = alerte.episodeKey
                aNotifier.append((colis, alerte))
            }
        }

        episodesNotifies = episodesNotifies.filter { idsActuels.contains($0.key) }
        return aNotifier
    }
}
