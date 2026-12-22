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
    let confiance: Int
    let resume: String
    let impactFetes: String?
    let etapes: [EtapeIA]
    let conseil: String?
    let source: String

    var estGemini: Bool { source == "gemini" }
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
