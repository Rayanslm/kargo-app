import ActivityKit
import Foundation
import SwiftUI
import UIKit

struct KargoActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var nom: String
        var transporteurNom: String
        var transporteurId: String? = nil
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
        var carteFichierDynamicIsland: String? = nil
        var carteVersion: Int = 0
        var estLivraisonAujourdhui: Bool = false
        var arretsRestants: Int? = nil
        var modeTransportLibelle: String? = nil
        var modeTransportSymbole: String? = nil
        var modeRetraitLibelle: String? = nil
        var accentTheme: String? = nil
        var pickupDeadline: String? = nil
        var hidePinOnLockScreen: Bool = true
        var isReadyForPickup: Bool = false

        enum CodingKeys: String, CodingKey {
            case nom, transporteurNom, transporteurId, symbole, statutRaw, statutLibelle, progression, lieuActuel, etaTexte, derniereMaj
            case codeRetrait, etaIA, dernierEvenement
            case carteFichier, carteFichierDynamicIsland, carteVersion, estLivraisonAujourdhui, arretsRestants
            case modeTransportLibelle, modeTransportSymbole, modeRetraitLibelle, accentTheme
            case pickupDeadline, hidePinOnLockScreen, isReadyForPickup
        }

        init(
            nom: String,
            transporteurNom: String,
            transporteurId: String? = nil,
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
            carteFichierDynamicIsland: String? = nil,
            carteVersion: Int = 0,
            estLivraisonAujourdhui: Bool = false,
            arretsRestants: Int? = nil,
            modeTransportLibelle: String? = nil,
            modeTransportSymbole: String? = nil,
            modeRetraitLibelle: String? = nil,
            accentTheme: String? = nil,
            pickupDeadline: String? = nil,
            hidePinOnLockScreen: Bool = true,
            isReadyForPickup: Bool = false
        ) {
            self.nom = nom
            self.transporteurNom = transporteurNom
            self.transporteurId = transporteurId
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
            self.carteFichierDynamicIsland = carteFichierDynamicIsland
            self.carteVersion = carteVersion
            self.estLivraisonAujourdhui = estLivraisonAujourdhui
            self.arretsRestants = arretsRestants
            self.modeTransportLibelle = modeTransportLibelle
            self.modeTransportSymbole = modeTransportSymbole
            self.modeRetraitLibelle = modeRetraitLibelle
            self.accentTheme = accentTheme
            self.pickupDeadline = pickupDeadline
            self.hidePinOnLockScreen = hidePinOnLockScreen
            self.isReadyForPickup = isReadyForPickup
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            nom = try c.decode(String.self, forKey: .nom)
            transporteurNom = try c.decode(String.self, forKey: .transporteurNom)
            transporteurId = try c.decodeIfPresent(String.self, forKey: .transporteurId)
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
            carteFichierDynamicIsland = try c.decodeIfPresent(String.self, forKey: .carteFichierDynamicIsland)
            carteVersion = try c.decodeIfPresent(Int.self, forKey: .carteVersion) ?? 0
            estLivraisonAujourdhui = try c.decodeIfPresent(Bool.self, forKey: .estLivraisonAujourdhui) ?? false
            arretsRestants = try c.decodeIfPresent(Int.self, forKey: .arretsRestants)
            modeTransportLibelle = try c.decodeIfPresent(String.self, forKey: .modeTransportLibelle)
            modeTransportSymbole = try c.decodeIfPresent(String.self, forKey: .modeTransportSymbole)
            modeRetraitLibelle = try c.decodeIfPresent(String.self, forKey: .modeRetraitLibelle)
            accentTheme = try c.decodeIfPresent(String.self, forKey: .accentTheme)
            pickupDeadline = try c.decodeIfPresent(String.self, forKey: .pickupDeadline)
            hidePinOnLockScreen = try c.decodeIfPresent(Bool.self, forKey: .hidePinOnLockScreen) ?? true
            isReadyForPickup = try c.decodeIfPresent(Bool.self, forKey: .isReadyForPickup) ?? false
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
    /// Quota maximal de fichiers JPEG conservés dans l'App Group (évite l'accumulation sur disque).
    static let quotaMaxFichiers = 12

    enum Variante: String, CaseIterable {
        case lockScreen = ""
        case dynamicIsland = "_di"
    }

    static func nomFichier(pour colisId: String, variante: Variante = .lockScreen) -> String {
        let propre = colisId
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
            .map(String.init)
            .joined()
        let base = propre.isEmpty ? "colis" : String(propre.prefix(64))
        return "\(base)\(variante.rawValue).jpg"
    }

    static func dossierCartes(baseURL: URL? = nil) -> URL? {
        let racine: URL?
        if let baseURL {
            racine = baseURL
        } else {
            // Ne jamais écrire dans Caches : le conteneur est propre à chaque processus et
            // l'extension WidgetKit ne pourrait pas lire une carte créée par l'app (et inversement).
            guard let gid = WidgetSnapshot.appGroupActif(),
                  let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: gid) else {
                return nil
            }
            racine = groupURL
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
    static func sauvegarder(
        data: Data,
        pour colisId: String,
        variante: Variante = .lockScreen,
        baseURL: URL? = nil,
        quotaMax: Int = quotaMaxFichiers
    ) -> String? {
        guard !data.isEmpty else { return nil }
        let fileName = nomFichier(pour: colisId, variante: variante)
        guard let url = urlCarte(nomFichier: fileName, baseURL: baseURL) else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            let proteges = Set(Variante.allCases.map { nomFichier(pour: colisId, variante: $0) })
            appliquerQuota(maxFichiers: quotaMax, garderNoms: proteges, baseURL: baseURL)
            return fileName
        } catch {
            return nil
        }
    }

    /// Éviction LRU par date de modification lorsque le dossier dépasse `maxFichiers`.
    static func appliquerQuota(
        maxFichiers: Int = quotaMaxFichiers,
        garderNoms: Set<String> = [],
        baseURL: URL? = nil
    ) {
        guard maxFichiers > 0,
              let dir = dossierCartes(baseURL: baseURL),
              let files = try? FileManager.default.contentsOfDirectory(
                  at: dir,
                  includingPropertiesForKeys: [.contentModificationDateKey],
                  options: [.skipsHiddenFiles]
              ),
              files.count > maxFichiers else {
            return
        }
        let tries = files.sorted { a, b in
            let dA = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let dB = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if dA != dB { return dA > dB }
            return a.lastPathComponent > b.lastPathComponent
        }
        var aSupprimer = files.count - maxFichiers
        for f in tries.reversed() where aSupprimer > 0 {
            if garderNoms.contains(f.lastPathComponent) { continue }
            try? FileManager.default.removeItem(at: f)
            aSupprimer -= 1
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
        for variante in Variante.allCases {
            let fileName = nomFichier(pour: colisId, variante: variante)
            if let url = urlCarte(nomFichier: fileName, baseURL: baseURL) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    static func nettoyerCartesObsoletes(garderIds: Set<String>, baseURL: URL? = nil) {
        guard let dir = dossierCartes(baseURL: baseURL),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return
        }
        var autorises: Set<String> = []
        for id in garderIds {
            for variante in Variante.allCases {
                autorises.insert(nomFichier(pour: id, variante: variante))
            }
        }
        for f in files where !autorises.contains(f.lastPathComponent) {
            try? FileManager.default.removeItem(at: f)
        }
    }
}

/// Formatage borné partagé entre la Live Activity (Dynamic Island + Écran verrouillé) et les tests unitaires
/// pour garantir zéro débordement / clipping sur iPhone 18 Pro Max.
enum KargoLiveActivityFormatter {
    static func bornerLabel(_ texte: String, max: Int) -> String {
        let propre = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard max > 1, propre.count > max else { return propre }
        return String(propre.prefix(max - 1)) + "…"
    }

    static func modeRetraitCourt(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let value = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        if value.contains("locker") || value.contains("consigne") { return "Locker" }
        if value.contains("relais") || value.contains("pickup") { return "Point relais" }
        if value.contains("domicile") || value.contains("home") { return "Domicile" }
        return bornerLabel(raw, max: 14)
    }

    static func badgeCourt(pour state: KargoActivityAttributes.ContentState, pin: String?, pct: Int) -> String {
        if let arrets = state.arretsRestants {
            let borne = max(0, min(arrets, 999))
            return borne <= 1 ? "1 arrêt" : "\(borne) arrêts"
        }
        let eta = state.etaTexte.trimmingCharacters(in: .whitespacesAndNewlines)
        if !eta.isEmpty {
            return badgeETA(eta, estAujourdhui: state.estLivraisonAujourdhui)
        }
        if let ia = state.etaIA?.trimmingCharacters(in: .whitespacesAndNewlines), !ia.isEmpty {
            return badgeETA(ia, estAujourdhui: state.estLivraisonAujourdhui)
        }
        if state.estLivraisonAujourdhui { return "Livraison" }
        if state.statut == .exception { return "Alerte" }
        if state.statut == .delivered { return "Terminé" }
        return "Suivi actif"
    }

    private static func badgeETA(_ raw: String, estAujourdhui: Bool) -> String {
        var texte = raw
        if estAujourdhui {
            texte = texte
                .replacingOccurrences(of: "Aujourd'hui", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: "Aujourd’hui", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return texte.isEmpty ? "Livraison" : bornerLabel(texte, max: 15)
    }

    static func compactTrailingText(pour state: KargoActivityAttributes.ContentState, pct: Int) -> String {
        if state.statut == .exception { return "Alerte" }
        if let arrets = state.arretsRestants {
            return "\(max(0, min(arrets, 99))) arr."
        }
        if state.statut == .outForDelivery || state.estLivraisonAujourdhui {
            if state.etaTexte.lowercased().contains("avant") || state.etaTexte.contains("h") {
                let court = state.etaTexte
                    .replacingOccurrences(of: "Avant ", with: "<")
                    .replacingOccurrences(of: "Aujourd'hui ", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !court.isEmpty && court.count <= 6 { return court }
            }
            return "Auj."
        }
        // La Dynamic Island compacte privilégie un état lisible ; le pourcentage
        // n'apporte rien ici et surcharge les informations de livraison.
        return "Suivi"
    }
}
