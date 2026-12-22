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

    var statut: StatutColis {
        StatutColis(rawValue: statutRaw) ?? .inTransit
    }
}

struct WidgetSnapshot: Codable {
    static let appGroup = "group.com.rayanslm.kargo"
    static let key = "kargo_widget_snapshot_v1"

    let misAJour: Date
    let nbActifs: Int
    let nbEnLivraison: Int
    let nbLivres: Int
    let items: [WidgetColisItem]

    static func sauvegarder(_ snapshot: WidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: appGroup),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    static func charger() -> WidgetSnapshot {
        guard let defaults = UserDefaults(suiteName: appGroup),
              let data = defaults.data(forKey: key),
              let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return WidgetSnapshot(
                misAJour: Date(),
                nbActifs: 0,
                nbEnLivraison: 0,
                nbLivres: 0,
                items: []
            )
        }
        return snap
    }
}
