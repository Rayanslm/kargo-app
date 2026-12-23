import Foundation
import SwiftUI

enum TVTypeBlocage: Equatable, Hashable {
    case douane(depuisJours: Int?)
    case sansMouvement(jours: Int)

    var icone: String {
        switch self {
        case .douane: return "building.columns.fill"
        case .sansMouvement: return "clock.badge.exclamationmark.fill"
        }
    }

    var libelleCarte: String {
        switch self {
        case .douane(let jours):
            if let jours, jours > 0 {
                return jours == 1 ? "En douane depuis 1 jour" : "En douane depuis \(jours) jours"
            }
            return "En douane"
        case .sansMouvement(let jours):
            return "Sans mouvement depuis \(jours) jours"
        }
    }

    var titreDetail: String {
        switch self {
        case .douane: return "Colis en douane"
        case .sansMouvement(let jours): return "Sans mouvement depuis \(jours) jours"
        }
    }

    var texteDetail: String {
        switch self {
        case .douane:
            return "Ouvre Kargo sur ton iPhone pour vérifier si une démarche est demandée."
        case .sansMouvement:
            return "Ouvre Kargo sur ton iPhone pour consulter le suivi."
        }
    }
}

enum TVBlocageColis {
    private static let motsDouane = [
        "douane", "dédouanement", "dedouanement", "customs", "import clearance", "held by customs"
    ]
    private static let motsDouaneTerminee = [
        "dédouanement import terminé", "dedouanement termine", "dédouanement terminé",
        "customs cleared", "released from customs", "cleared customs", "import clearance completed"
    ]

    static func detecter(pour colis: Colis, maintenant: Date = Date()) -> TVTypeBlocage? {
        // Exclure livrés, archivés, commandés ou en point relais
        if colis.archive || colis.statut == .delivered || colis.statut == .ordered {
            return nil
        }
        if colis.aUnCodeRetrait || (colis.noteRelais != nil && colis.statut == .outForDelivery) {
            return nil
        }

        let etapesTriees = colis.etapes.sorted { $0.date > $1.date }

        // 1. Douane prioritaire sur « sans mouvement »
        if let derniere = etapesTriees.first {
            let texte = "\(derniere.titre) \(derniere.detail) \(colis.lieuActuel)".lowercased()
            let estTermine = motsDouaneTerminee.contains { texte.contains($0) }
            let estEnDouane = !estTermine && motsDouane.contains { texte.contains($0) }
            if estEnDouane {
                let jours = Calendar.current.dateComponents([.day], from: derniere.date, to: maintenant).day
                return .douane(depuisJours: (jours ?? 0) > 0 ? jours : nil)
            }
        }

        // 2. Sans mouvement >= 72 h depuis la dernière étape transporteur
        if let derniereDate = etapesTriees.first?.date {
            let heures = maintenant.timeIntervalSince(derniereDate) / 3600.0
            if heures >= 72.0 {
                let jours = max(3, Int(floor(heures / 24.0)))
                return .sansMouvement(jours: jours)
            }
        }

        return nil
    }
}
