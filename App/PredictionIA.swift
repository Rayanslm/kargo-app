import Foundation

struct EtapeIA: Codable, Hashable, Identifiable {
    var id: String { nom + duree }
    let nom: String
    let duree: String
    let statut: String
    let detail: String
}

/// Prédiction d'arrivée calculée côté minipc (Gemini ou heuristique).
struct PredictionIA: Codable, Hashable {
    let dateEstimeeIA: String
    var dateEstimeeISO: String? = nil
    let confiance: Int
    let resume: String
    let impactFetes: String?
    let etapes: [EtapeIA]
    let conseil: String?
    let source: String
    var historique: HistoriqueTransporteur? = nil

    var estGemini: Bool { source == "gemini" }

    /// Date ISO (AAAA-MM-JJ) en jour civil Europe/Paris.
    var dateISO: Date? {
        guard let s = dateEstimeeISO, s.count >= 10 else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.timeZone = TimeZone(identifier: "Europe/Paris")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: String(s.prefix(10)))
    }
}

/// Fiabilité mesurée des prédictions IA pour un transporteur (calibrage Gemini).
struct HistoriqueTransporteur: Codable, Hashable {
    let transporteur: String
    let nbLivraisons: Int
    let ecartMoyenHeures: Double
    let tauxExact24h: Int

    var libelleCalibrage: String {
        let h = ecartMoyenHeures
        let ecart: String
        if abs(h) < 6 {
            ecart = "pile à l'heure en moyenne"
        } else if abs(h) < 36 {
            ecart = "écart moyen \(h > 0 ? "+" : "−")\(Int(abs(h).rounded())) h"
        } else {
            let j = abs(h) / 24
            ecart = "écart moyen \(h > 0 ? "+" : "−")\(String(format: "%.1f", locale: Locale(identifier: "fr_FR"), j)) j"
        }
        return "Calibré sur \(nbLivraisons) livraison\(nbLivraisons > 1 ? "s" : "") \(transporteur) (\(ecart), \(tauxExact24h) % à ±24 h)"
    }
}

/// Historique local des prédictions par colis et écarts réels par transporteur.
enum HistoriquePredictionsIA {
    private static let cleColis = "kargo_ia_predictions_colis_v1"
    private static let cleTransp = "kargo_ia_fiabilite_transporteurs_v1"
    private static let cleNotifs = "kargo_ia_decalages_notifies_v1"

    struct SuiviColis: Codable {
        var premiereISO: String
        var derniereISO: String
        var dernierLibelle: String
        var confiance: Int
        var transporteur: String
        var mesure: Bool = false
    }

    struct Stats: Codable {
        var nb: Int = 0
        var sommeEcartHeures: Double = 0
        var nbExact24h: Int = 0
    }

    private static func lire<T: Decodable>(_ cle: String, _ t: T.Type) -> T? {
        guard let d = UserDefaults.standard.data(forKey: cle) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    private static func ecrire<T: Encodable>(_ v: T, _ cle: String) {
        if let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: cle) }
    }

    static func suivis() -> [String: SuiviColis] { lire(cleColis, [String: SuiviColis].self) ?? [:] }

    static func suivi(_ colisId: UUID) -> SuiviColis? { suivis()[colisId.uuidString] }

    /// Enregistre la prédiction et renvoie l'ancienne date ISO si elle existait.
    @discardableResult
    static func enregistrer(_ p: PredictionIA, colisId: UUID, transporteur: String) -> String? {
        guard let iso = p.dateEstimeeISO, iso.count >= 10 else { return nil }
        var all = suivis()
        let ancien = all[colisId.uuidString]
        var s = ancien ?? SuiviColis(premiereISO: iso, derniereISO: iso, dernierLibelle: p.dateEstimeeIA, confiance: p.confiance, transporteur: transporteur)
        s.derniereISO = iso
        s.dernierLibelle = p.dateEstimeeIA
        s.confiance = p.confiance
        s.transporteur = transporteur
        all[colisId.uuidString] = s
        if all.count > 200 {
            for k in all.filter({ $0.value.mesure }).keys.prefix(all.count - 200) { all.removeValue(forKey: k) }
        }
        ecrire(all, cleColis)
        return ancien?.derniereISO
    }

    /// Calcule l'écart réel pour les colis livrés pas encore mesurés.
    static func mesurerLivraisons(_ colis: [Colis]) {
        var all = suivis()
        guard !all.isEmpty else { return }
        var stats = lire(cleTransp, [String: Stats].self) ?? [:]
        var change = false
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "Europe/Paris")
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        for c in colis where c.statut == .delivered && !c.estDemo {
            guard var s = all[c.id.uuidString], !s.mesure, let reelle = c.dateLivraison ?? c.dateLivraisonReelle,
                  let predite = f.date(from: String(s.derniereISO.prefix(10)) + " 14:00") else { continue }
            let ecart = reelle.timeIntervalSince(predite) / 3600
            var st = stats[s.transporteur] ?? Stats()
            st.nb += 1
            st.sommeEcartHeures += ecart
            if abs(ecart) <= 24 { st.nbExact24h += 1 }
            stats[s.transporteur] = st
            s.mesure = true
            all[c.id.uuidString] = s
            change = true
        }
        if change {
            ecrire(all, cleColis)
            ecrire(stats, cleTransp)
        }
    }

    static func historique(transporteur: String) -> HistoriqueTransporteur? {
        guard let st = (lire(cleTransp, [String: Stats].self) ?? [:])[transporteur], st.nb > 0 else { return nil }
        return HistoriqueTransporteur(
            transporteur: transporteur,
            nbLivraisons: st.nb,
            ecartMoyenHeures: (st.sommeEcartHeures / Double(st.nb) * 10).rounded() / 10,
            tauxExact24h: Int((Double(st.nbExact24h) / Double(st.nb) * 100).rounded())
        )
    }

    /// Déduplication des alertes de décalage (une seule par colis et par date).
    static func dejaNotifie(colisId: UUID, iso: String) -> Bool {
        let set = lire(cleNotifs, [String].self) ?? []
        return set.contains("\(colisId.uuidString)|\(iso)")
    }

    static func marquerNotifie(colisId: UUID, iso: String) {
        var set = lire(cleNotifs, [String].self) ?? []
        set.append("\(colisId.uuidString)|\(iso)")
        ecrire(Array(set.suffix(300)), cleNotifs)
    }
}

/// Cache local des prédictions (ouvertures suivantes instantanées).
enum PredictionIACache {
    private static let cle = "kargo_predictions_ia_v1"

    private struct Entree: Codable {
        let signature: String
        let prediction: PredictionIA
        let date: Date
    }

    static func signature(_ c: Colis) -> String {
        let derniere = c.etapes.map(\.date).max()?.timeIntervalSince1970 ?? 0
        return "\(c.statut.rawValue)|\(Int(derniere))|\(c.lieuActuel)|\(c.noteRelais ?? "")"
    }

    private static func tout() -> [String: Entree] {
        guard let data = UserDefaults.standard.data(forKey: cle),
              let dict = try? JSONDecoder().decode([String: Entree].self, from: data) else { return [:] }
        return dict
    }

    static func charger(pour c: Colis) -> PredictionIA? {
        guard let e = tout()[c.id.uuidString], e.signature == signature(c),
              Date().timeIntervalSince(e.date) < 6 * 3600 else { return nil }
        return e.prediction
    }

    static func enregistrer(_ p: PredictionIA, pour c: Colis) {
        var dict = tout()
        dict[c.id.uuidString] = Entree(signature: signature(c), prediction: p, date: Date())
        if dict.count > 60 {
            for (k, _) in dict.sorted(by: { $0.value.date < $1.value.date }).prefix(dict.count - 60) {
                dict.removeValue(forKey: k)
            }
        }
        if let data = try? JSONEncoder().encode(dict) {
            UserDefaults.standard.set(data, forKey: cle)
        }
    }
}
