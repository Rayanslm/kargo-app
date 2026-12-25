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

    /// Vérifie qu'un binaire image correspond bien à une vraie photo de livraison (et non à un pixel 1×1,
    /// une icône de réseau social, un logo minuscule ou une bannière horizontale).
    static func estPhotoLivraisonValide(_ data: Data) -> Bool {
        guard data.count >= 2_000, data.count <= 12_000_000 else { return false }
        guard let image = UIImage(data: data) else { return false }
        let w = image.size.width * image.scale
        let h = image.size.height * image.scale
        guard w >= 120, h >= 120 else { return false }
        let ratio = max(w / h, h / w)
        return ratio <= 3.8
    }

    /// Enregistre en local (JPEG compressé) une photo POD prise par le transporteur afin qu'elle reste consultable hors-ligne.
    static func sauvegarderPhotoTransporteur(data: Data, colisId: UUID) -> String? {
        guard estPhotoLivraisonValide(data), let image = UIImage(data: data) else { return nil }
        let redim = redimensionner(image, maxCote: 1600)
        guard let jpeg = redim.jpegData(compressionQuality: 0.78) else { return nil }
        assurerDossier()
        let filename = "pod-\(colisId.uuidString)-\(Int(Date().timeIntervalSince1970)).jpg"
        do {
            try jpeg.write(to: url(pour: filename), options: .atomic)
            return filename
        } catch {
            return nil
        }
    }

    static func sauvegarderPhotoTransporteurAsync(data: Data, colisId: UUID) async -> String? {
        await Task.detached(priority: .utility) {
            sauvegarderPhotoTransporteur(data: data, colisId: colisId)
        }.value
    }

    /// Télécharge une photo POD distante (lien signé temporaire Amazon, DPD, Evri, etc.) et la met en cache localement.
    static func telechargerEtMettreEnCachePhotoTransporteur(url: URL, colisId: UUID) async -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 19_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/19.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue("image/jpeg,image/png,image/webp,image/*;q=0.8", forHTTPHeaderField: "Accept")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse {
                guard (200..<300).contains(http.statusCode) else { return nil }
                if let ct = http.value(forHTTPHeaderField: "Content-Type")?.lowercased(),
                   !ct.isEmpty,
                   !ct.contains("image") && !ct.contains("octet-stream") {
                    return nil
                }
            }
            return await sauvegarderPhotoTransporteurAsync(data: data, colisId: colisId)
        } catch {
            return nil
        }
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

    /// Génère une photo POD transporteur de démonstration réaliste (800×520 px, horodatée) pour les colis de démo uniquement.
    static func creerPhotoPODDemo(colisId: UUID, transporteur: String, lieu: String, date: Date = Date()) -> String? {
        let taille = CGSize(width: 800, height: 520)
        let renderer = UIGraphicsImageRenderer(size: taille)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(origin: .zero, size: taille)

            // Fond : hall lumineux / comptoir de point relais (tons chauds pierre & bois clair)
            let wallColors = [
                UIColor(red: 0.90, green: 0.92, blue: 0.95, alpha: 1).cgColor,
                UIColor(red: 0.80, green: 0.83, blue: 0.88, alpha: 1).cgColor,
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: wallColors, locations: [0, 1]) {
                cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 340), options: [])
            }

            // Comptoir / sol en chêne clair
            let deskColors = [
                UIColor(red: 0.77, green: 0.67, blue: 0.54, alpha: 1).cgColor,
                UIColor(red: 0.64, green: 0.53, blue: 0.41, alpha: 1).cgColor,
            ] as CFArray
            if let gradDesk = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: deskColors, locations: [0, 1]) {
                cg.drawLinearGradient(gradDesk, start: CGPoint(x: 0, y: 325), end: CGPoint(x: 0, y: taille.height), options: [])
            }
            UIColor(white: 0.42, alpha: 0.25).setFill()
            cg.fill(CGRect(x: 0, y: 324, width: taille.width, height: 3))

            // Ombre douce sous le colis
            UIColor.black.withAlphaComponent(0.22).setFill()
            cg.fillEllipse(in: CGRect(x: 205, y: 365, width: 390, height: 48))

            // Carton principal (face avant + dessus perspective douce)
            let boxFront = UIBezierPath(roundedRect: CGRect(x: 245, y: 205, width: 310, height: 180), cornerRadius: 12)
            UIColor(red: 0.79, green: 0.62, blue: 0.43, alpha: 1).setFill()
            boxFront.fill()
            UIColor(red: 0.60, green: 0.44, blue: 0.27, alpha: 0.7).setStroke()
            boxFront.lineWidth = 2
            boxFront.stroke()

            // Face supérieure du carton
            let boxTop = UIBezierPath()
            boxTop.move(to: CGPoint(x: 248, y: 210))
            boxTop.addLine(to: CGPoint(x: 288, y: 158))
            boxTop.addLine(to: CGPoint(x: 512, y: 158))
            boxTop.addLine(to: CGPoint(x: 552, y: 210))
            boxTop.close()
            UIColor(red: 0.85, green: 0.70, blue: 0.51, alpha: 1).setFill()
            boxTop.fill()

            // Bande adhésive kraft centrale
            UIColor(red: 0.68, green: 0.51, blue: 0.34, alpha: 0.85).setFill()
            cg.fill(CGRect(x: 382, y: 158, width: 36, height: 227))

            // Étiquette transporteur blanche + code-barres
            let labelRect = CGRect(x: 274, y: 235, width: 156, height: 112)
            let labelPath = UIBezierPath(roundedRect: labelRect, cornerRadius: 8)
            UIColor.white.setFill()
            labelPath.fill()
            UIColor(red: 0.11, green: 0.31, blue: 0.85, alpha: 1).setFill()
            cg.fill(CGRect(x: 274, y: 235, width: 156, height: 22))

            let labelTitleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 11, weight: .bold),
                .foregroundColor: UIColor.white,
            ]
            NSString(string: transporteur.uppercased()).draw(at: CGPoint(x: 284, y: 239), withAttributes: labelTitleAttrs)

            // Lignes simulées d'adresse + code-barres
            UIColor(white: 0.25, alpha: 0.85).setFill()
            cg.fill(CGRect(x: 284, y: 266, width: 96, height: 5))
            cg.fill(CGRect(x: 284, y: 277, width: 120, height: 4))
            for i in 0..<22 {
                let bw: CGFloat = (i % 3 == 0) ? 4 : 2
                cg.fill(CGRect(x: 284 + CGFloat(i) * 6.0, y: 294, width: bw, height: 38))
            }

            // Bandeau d'horodatage POD en bas (style photo livreur)
            // Tampon discret d'horodatage POD en haut à droite (laisse le bas dégagé pour l'overlay UI)
            let df = DateFormatter()
            df.locale = Locale(identifier: "fr_FR")
            df.dateFormat = "dd MMM yyyy · HH:mm"
            let horodatage = df.string(from: date)

            let stampRect = CGRect(x: taille.width - 320, y: 20, width: 298, height: 48)
            let stampPath = UIBezierPath(roundedRect: stampRect, cornerRadius: 14)
            UIColor.black.withAlphaComponent(0.55).setFill()
            stampPath.fill()

            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 12, weight: .bold),
                .foregroundColor: UIColor(red: 0.25, green: 0.88, blue: 0.64, alpha: 1),
            ]
            NSString(string: "POD \(transporteur.uppercased())").draw(at: CGPoint(x: stampRect.minX + 14, y: stampRect.minY + 7), withAttributes: badgeAttrs)

            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: UIColor.white.withAlphaComponent(0.92),
            ]
            NSString(string: horodatage).draw(at: CGPoint(x: stampRect.minX + 14, y: stampRect.minY + 25), withAttributes: subAttrs)
            _ = lieu
            _ = rect
        }
        guard let jpeg = image.jpegData(compressionQuality: 0.82) else { return nil }
        return sauvegarderPhotoTransporteur(data: jpeg, colisId: colisId)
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
