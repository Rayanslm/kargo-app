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
        var dernierEvenement: String? = nil

        enum CodingKeys: String, CodingKey {
            case nom, transporteurNom, symbole, statutRaw, statutLibelle, progression, lieuActuel, etaTexte, derniereMaj, codeRetrait, etaIA, dernierEvenement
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
            dernierEvenement: String? = nil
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
        }

        var statut: StatutColis {
            StatutColis(rawValue: statutRaw) ?? .inTransit
        }
    }

    let colisId: String
    let marchand: String
    let numeroSuivi: String
}
