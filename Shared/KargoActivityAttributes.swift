import ActivityKit
import Foundation
import SwiftUI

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

        var statut: StatutColis {
            StatutColis(rawValue: statutRaw) ?? .inTransit
        }
    }

    let colisId: String
    let marchand: String
    let numeroSuivi: String
}
