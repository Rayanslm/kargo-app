import ActivityKit
import Foundation
import SwiftUI
import UIKit

struct KargoActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var nom: String
        var transporteurNom: String
        var symbole: String
        var statutRaw: String
        var statutLibelle: String
        var progression: Double
        var lieuActuel: String
        var etaTexte: String
        var derniereMaj: Date
        var codeRetrait: String? = nil
        var etaIA: String? = nil
        var dernierEvenement: String? = nil
        var carteFichier: String? = nil
        var carteVersion: Int = 0
        var estLivraisonAujourdhui: Bool = false
        var arretsRestants: Int? = nil

        enum CodingKeys: String, CodingKey {
            case nom, transporteurNom, symbole, statutRaw, statutLibelle, progression, lieuActuel, etaTexte, derniereMaj
            case codeRetrait, etaIA, dernierEvenement
            case carteFichier, carteVersion, estLivraisonAujourdhui, arretsRestants
        }

        init(
            nom: String,
            transporteurNom: String,
            symbole: String,
            statutRaw: String,
            statutLibelle: String,
            progression: Double,
            lieuActuel: String,
            etaTexte: String,
            derniereMaj: Date,
            codeRetrait: String? = nil,
            etaIA: String? = nil,
            dernierEvenement: String? = nil,
            carteFichier: String? = nil,
            carteVersion: Int = 0,
            estLivraisonAujourdhui: Bool = false,
            arretsRestants: Int? = nil
        ) {
            self.nom = nom
            self.transporteurNom = transporteurNom
            self.symbole = symbole
            self.statutRaw = statutRaw
            self.statutLibelle = statutLibelle
            self.progression = progression
            self.lieuActuel = lieuActuel
            self.etaTexte = etaTexte
            self.derniereMaj = derniereMaj
            self.codeRetrait = codeRetrait
            self.etaIA = etaIA
            self.dernierEvenement = dernierEvenement
            self.carteFichier = carteFichier
            self.carteVersion = carteVersion
            self.estLivraisonAujourdhui = estLivraisonAujourdhui
            self.arretsRestants = arretsRestants
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            nom = try c.decode(String.self, forKey: .nom)
            transporteurNom = try c.decode(String.self, forKey: .transporteurNom)
            symbole = try c.decode(String.self, forKey: .symbole)
            statutRaw = try c.decode(String.self, forKey: .statutRaw)
            statutLibelle = try c.decode(String.self, forKey: .statutLibelle)
            progression = try c.decode(Double.self, forKey: .progression)
            lieuActuel = try c.decode(String.self, forKey: .lieuActuel)
            etaTexte = try c.decode(String.self, forKey: .etaTexte)
            derniereMaj = try c.decode(Date.self, forKey: .derniereMaj)
            codeRetrait = try c.decodeIfPresent(String.self, forKey: .codeRetrait)
            etaIA = try c.decodeIfPresent(String.self, forKey: .etaIA)
            dernierEvenement = try c.decodeIfPresent(String.self, forKey: .dernierEvenement)
            carteFichier = try c.decodeIfPresent(String.self, forKey: .carteFichier)
            carteVersion = try c.decodeIfPresent(Int.self, forKey: .carteVersion) ?? 0
            estLivraisonAujourdhui = try c.decodeIfPresent(Bool.self, forKey: .estLivraisonAujourdhui) ?? false
            arretsRestants = try c.decodeIfPresent(Int.self, forKey: .arretsRestants)
        }

        var statut: StatutColis {
            StatutColis(rawValue: statutRaw) ?? .inTransit
        }
    }

    let colisId: String
    let marchand: String
    let numeroSuivi: String
}

/// Stockage partagé des captures MapKit de Live Activity dans l'App Group (`group.com.rayanslm.kargo`,
/// compatible avec le suffixe d'équipe SideStore via `WidgetSnapshot.appGroupActif()`).
enum KargoLiveActivityMapStore {
    static let nomDossier = "live_activity_maps"

    static func nomFichier(pour colisId: String) -> String {
        let propre = colisId
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
            .map(String.init)
            .joined()
        let base = propre.isEmpty ? "colis" : String(propre.prefix(64))
        return "\(base).jpg"
    }

    static func dossierCartes(baseURL: URL? = nil) -> URL? {
        let racine: URL?
        if let baseURL {
            racine = baseURL
        } else if let gid = WidgetSnapshot.appGroupActif(),
                  let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: gid) {
            racine = groupURL
        } else {
            racine = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        }
        guard let dir = racine?.appendingPathComponent(nomDossier, isDirectory: true) else { return nil }
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func urlCarte(nomFichier rawName: String, baseURL: URL? = nil) -> URL? {
        let safe = (rawName as NSString).lastPathComponent
        guard !safe.isEmpty, safe != ".", safe != ".." else { return nil }
        return dossierCartes(baseURL: baseURL)?.appendingPathComponent(safe)
    }

    @discardableResult
    static func sauvegarder(data: Data, pour colisId: String, baseURL: URL? = nil) -> String? {
        guard !data.isEmpty else { return nil }
        let fileName = nomFichier(pour: colisId)
        guard let url = urlCarte(nomFichier: fileName, baseURL: baseURL) else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    static func chargerImage(nomFichier rawName: String?, baseURL: URL? = nil) -> UIImage? {
        guard let rawName, !rawName.isEmpty,
              let url = urlCarte(nomFichier: rawName, baseURL: baseURL),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return UIImage(data: data)
    }

    static func supprimerCarte(pour colisId: String, baseURL: URL? = nil) {
        let fileName = nomFichier(pour: colisId)
        if let url = urlCarte(nomFichier: fileName, baseURL: baseURL) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func nettoyerCartesObsoletes(garderIds: Set<String>, baseURL: URL? = nil) {
        guard let dir = dossierCartes(baseURL: baseURL),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return
        }
        let autorises = Set(garderIds.map { nomFichier(pour: $0) })
        for f in files where !autorises.contains(f.lastPathComponent) {
            try? FileManager.default.removeItem(at: f)
        }
    }
}
