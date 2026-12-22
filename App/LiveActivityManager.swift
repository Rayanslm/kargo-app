import Observation
import ActivityKit
import Foundation

@MainActor
@Observable
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    var colisEpingleId: String?

    private init() {
        colisEpingleId = Activity<KargoActivityAttributes>.activities.first?.attributes.colisId
    }

    func estEpingle(_ colis: Colis) -> Bool {
        Activity<KargoActivityAttributes>.activities.contains {
            $0.attributes.colisId == colis.id.uuidString
        }
    }

    func basculer(_ colis: Colis) async -> String {
        if estEpingle(colis) {
            await desepingler(colisId: colis.id.uuidString)
            return "Live Activity retirée."
        } else {
            return await epingler(colis)
        }
    }

    func epingler(_ colis: Colis) async -> String {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            return "Active les Activités en direct dans Réglages iOS › Kargo."
        }
        // Remplace l'activité précédente si une autre était épinglée
        for act in Activity<KargoActivityAttributes>.activities {
            await act.end(nil, dismissalPolicy: .immediate)
        }

        let attrs = KargoActivityAttributes(
            colisId: colis.id.uuidString,
            nom: colis.nom,
            marchand: colis.marchand,
            numeroSuivi: colis.numeroSuivi,
            transporteurNom: colis.transporteur.nom,
            symbole: colis.transporteur.symbole
        )
        let state = KargoActivityAttributes.ContentState(
            statutRaw: colis.statut.rawValue,
            statutLibelle: colis.statut.libelle,
            progression: colis.progression,
            lieuActuel: colis.lieuActuel,
            etaTexte: colis.etaTexte ?? "",
            derniereMaj: colis.derniereMaj
        )
        do {
            _ = try Activity.request(
                attributes: attrs,
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(3600)),
                pushType: nil
            )
            colisEpingleId = colis.id.uuidString
            return "Colis épinglé sur l'écran verrouillé et la Dynamic Island !"
        } catch {
            return "Live Activity impossible : \(error.localizedDescription)"
        }
    }

    func desepingler(colisId: String) async {
        for act in Activity<KargoActivityAttributes>.activities where act.attributes.colisId == colisId {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        colisEpingleId = Activity<KargoActivityAttributes>.activities.first?.attributes.colisId
    }

    func mettreAJour(colis: Colis) async {
        let state = KargoActivityAttributes.ContentState(
            statutRaw: colis.statut.rawValue,
            statutLibelle: colis.statut.libelle,
            progression: colis.progression,
            lieuActuel: colis.lieuActuel,
            etaTexte: colis.etaTexte ?? "",
            derniereMaj: colis.derniereMaj
        )
        for act in Activity<KargoActivityAttributes>.activities where act.attributes.colisId == colis.id.uuidString {
            await act.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(3600)))
        }
    }
}
