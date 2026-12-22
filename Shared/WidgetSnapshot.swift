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
    static let baseAppGroup = "group.com.rayanslm.kargo"
    static let key = "kargo_widget_snapshot_v1"

    let misAJour: Date
    let nbActifs: Int
    let nbEnLivraison: Int
    let nbLivres: Int
    let items: [WidgetColisItem]

    /// Résout dynamiquement l'App Group compatible SideStore (suffixe d'équipe ajouté lors de la re-signature).
    static func appGroupActif() -> String? {
        var candidats: [String] = [baseAppGroup]

        if let bid = Bundle.main.bundleIdentifier {
            let appBid = bid.hasSuffix(".widget")
                ? String(bid.dropLast(".widget".count))
                : bid
            let appGroupFromBid = "group.\(appBid)"
            if !candidats.contains(appGroupFromBid) {
                candidats.append(appGroupFromBid)
            }
            if let range = appBid.range(of: "com.rayanslm.kargo.") {
                let suffix = String(appBid[range.upperBound...])
                if !suffix.isEmpty {
                    let g1 = "\(baseAppGroup).\(suffix)"
                    if !candidats.contains(g1) { candidats.append(g1) }
                }
            }
            let parts = appBid.split(separator: ".").map(String.init)
            if let last = parts.last, last != "kargo" {
                let g2 = "\(baseAppGroup).\(last)"
                if !candidats.contains(g2) { candidats.append(g2) }
            }
        }

        let fm = FileManager.default
        for gid in candidats {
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

    static func charger() -> WidgetSnapshot {
        if let gid = appGroupActif() {
            if let defaults = UserDefaults(suiteName: gid),
               let data = defaults.data(forKey: key),
               let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) {
                return snap
            }
            if let fileURL = snapshotFileURL(for: gid),
               let data = try? Data(contentsOf: fileURL),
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
