import ActivityKit
import Foundation
import SwiftUI

struct KargoActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var statutRaw: String
        var statutLibelle: String
        var progression: Double
        var lieuActuel: String
        var etaTexte: String
        var derniereMaj: Date

        var statut: StatutColis {
            StatutColis(rawValue: statutRaw) ?? .inTransit
        }
    }

    let colisId: String
    let nom: String
    let marchand: String
    let numeroSuivi: String
    let transporteurNom: String
    let symbole: String
}
