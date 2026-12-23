import Foundation
import UIKit

enum PreuveDepotStorage {
    private static var dossierURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("preuves", isDirectory: true)
    }

    private static func assurerDossier() {
        try? FileManager.default.createDirectory(at: dossierURL, withIntermediateDirectories: true)
    }

    static func url(pour nomFichier: String) -> URL {
        let propre = (nomFichier as NSString).lastPathComponent
        return dossierURL.appendingPathComponent(propre)
    }

    static func existe(nomFichier: String?) -> Bool {
        guard let nomFichier, !nomFichier.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: url(pour: nomFichier).path)
    }

    static func lireData(nomFichier: String?) -> Data? {
        guard let nomFichier, !nomFichier.isEmpty else { return nil }
        return try? Data(contentsOf: url(pour: nomFichier))
    }

    @discardableResult
    static func enregistrerData(_ data: Data, nomFichier: String) -> Bool {
        let propre = (nomFichier as NSString).lastPathComponent
        guard !propre.isEmpty, propre.hasSuffix(".jpg"), !data.isEmpty else { return false }
        assurerDossier()
        do {
            try data.write(to: url(pour: propre), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func sauvegarder(data: Data, colisId: UUID) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let redim = redimensionner(image, maxCote: 1600)
        guard let jpeg = redim.jpegData(compressionQuality: 0.72) else { return nil }
        assurerDossier()
        let filename = "preuve-\(colisId.uuidString)-\(Int(Date().timeIntervalSince1970)).jpg"
        do {
            try jpeg.write(to: url(pour: filename), options: .atomic)
            return filename
        } catch {
            return nil
        }
    }

    static func sauvegarderAsync(data: Data, colisId: UUID) async -> String? {
        await Task.detached(priority: .userInitiated) {
            sauvegarder(data: data, colisId: colisId)
        }.value
    }

    static func charger(nomFichier: String?) -> UIImage? {
        guard let data = lireData(nomFichier: nomFichier) else { return nil }
        return UIImage(data: data)
    }

    static func chargerAsync(nomFichier: String?) async -> UIImage? {
        guard let nomFichier, !nomFichier.isEmpty else { return nil }
        return await Task.detached(priority: .userInitiated) {
            charger(nomFichier: nomFichier)
        }.value
    }

    static func supprimer(nomFichier: String?) {
        guard let nomFichier, !nomFichier.isEmpty else { return }
        try? FileManager.default.removeItem(at: url(pour: nomFichier))
    }

    private static func redimensionner(_ image: UIImage, maxCote: CGFloat) -> UIImage {
        let taille = image.size
        let plusGrand = max(taille.width, taille.height)
        guard plusGrand > maxCote, plusGrand > 0 else { return image }
        let echelle = maxCote / plusGrand
        let nouvelleTaille = CGSize(width: (taille.width * echelle).rounded(), height: (taille.height * echelle).rounded())
        let renderer = UIGraphicsImageRenderer(size: nouvelleTaille)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: nouvelleTaille))
        }
    }
}


struct OperationPreuveEnAttente: Codable, Hashable {
    enum Nature: String, Codable { case upload, suppression }
    let nature: Nature
    let nomFichier: String
}

/// File persistante des opérations de preuves à rejouer quand le minipc répond.
enum FileAttentePreuves {
    private static let cle = "kargo_preuves_en_attente_v1"

    static func charger() -> [OperationPreuveEnAttente] {
        guard let data = UserDefaults.standard.data(forKey: cle),
              let ops = try? JSONDecoder().decode([OperationPreuveEnAttente].self, from: data) else { return [] }
        return ops
    }

    private static func sauver(_ ops: [OperationPreuveEnAttente]) {
        if let data = try? JSONEncoder().encode(ops) {
            UserDefaults.standard.set(data, forKey: cle)
        }
    }

    static func ajouter(_ op: OperationPreuveEnAttente) {
        var ops = charger()
        ops.removeAll { $0.nomFichier == op.nomFichier }
        ops.append(op)
        sauver(ops)
    }

    static func retirer(_ op: OperationPreuveEnAttente) {
        var ops = charger()
        ops.removeAll { $0 == op }
        sauver(ops)
    }
}
