import Foundation

struct TVTopShelfParcelItem: Codable, Hashable, Identifiable {
    let id: String
    let numeroSuivi: String
    let nom: String
    let marchand: String
    let transporteurNom: String
    let statutRaw: String
    let statutLibelle: String
    let etaTexte: String?
    let lieuActuel: String
    let progression: Double
}

struct TVTopShelfSnapshot: Codable {
    let updatedAt: Date
    let activeCount: Int
    let alertCount: Int
    let items: [TVTopShelfParcelItem]

    static let appGroupID = "group.com.rayanslm.kargo"
    static let fileName = "kargo_tv_topshelf_v1.json"

    static func fileURL() -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appendingPathComponent(fileName)
    }

    static func save(_ snapshot: TVTopShelfSnapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        if let url = fileURL() {
            try? data.write(to: url, options: [.atomic])
        }
        if let sharedDefaults = UserDefaults(suiteName: appGroupID) {
            sharedDefaults.set(data, forKey: "kargo_tv_topshelf_snapshot")
        }
    }

    static func load() -> TVTopShelfSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let url = fileURL(),
           let data = try? Data(contentsOf: url),
           let snap = try? decoder.decode(TVTopShelfSnapshot.self, from: data) {
            return snap
        }
        if let sharedDefaults = UserDefaults(suiteName: appGroupID),
           let data = sharedDefaults.data(forKey: "kargo_tv_topshelf_snapshot"),
           let snap = try? decoder.decode(TVTopShelfSnapshot.self, from: data) {
            return snap
        }
        return nil
    }
}
