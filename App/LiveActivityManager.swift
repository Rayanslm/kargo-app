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

    func rafraichirEtat() {
        colisEpingleId = Activity<KargoActivityAttributes>.activities.first?.attributes.colisId
    }

    func estEpingle(_ colis: Colis) -> Bool {
        colisEpingleId == colis.id.uuidString
    }

    func basculer(_ colis: Colis) async -> String {
        KargoHaptics.impact(.medium)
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
        for act in Activity<KargoActivityAttributes>.activities {
            await act.end(nil, dismissalPolicy: .immediate)
        }

        let attrs = KargoActivityAttributes(
            colisId: colis.id.uuidString,
            marchand: colis.marchand,
            numeroSuivi: colis.numeroSuivi
        )
        let state = makeContentState(colis)
        do {
            _ = try Activity.request(
                attributes: attrs,
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(3600)),
                pushType: nil
            )
            colisEpingleId = colis.id.uuidString
            KargoHaptics.success()
            return "Colis épinglé sur l'écran verrouillé et la Dynamic Island !"
        } catch {
            KargoHaptics.error()
            return "Live Activity impossible : \(error.localizedDescription)"
        }
    }

    func desepingler(colisId: String) async {
        for act in Activity<KargoActivityAttributes>.activities where act.attributes.colisId == colisId {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        colisEpingleId = Activity<KargoActivityAttributes>.activities.first?.attributes.colisId
    }

    func desepinglerSiPresent(ids: Set<String>) async {
        guard !ids.isEmpty else { return }
        for act in Activity<KargoActivityAttributes>.activities where ids.contains(act.attributes.colisId) {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        colisEpingleId = Activity<KargoActivityAttributes>.activities.first?.attributes.colisId
    }

    func mettreAJour(colis: Colis) async {
        if colis.statut == .delivered || colis.archive {
            await desepingler(colisId: colis.id.uuidString)
            return
        }
        let state = makeContentState(colis)
        for act in Activity<KargoActivityAttributes>.activities where act.attributes.colisId == colis.id.uuidString {
            await act.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(3600)))
        }
    }

    private func makeContentState(_ colis: Colis) -> KargoActivityAttributes.ContentState {
        KargoActivityAttributes.ContentState(
            nom: colis.nom,
            transporteurNom: colis.transporteur.nom,
            symbole: colis.transporteur.symbole,
            statutRaw: colis.statut.rawValue,
            statutLibelle: colis.statut.libelle,
            progression: colis.progression,
            lieuActuel: colis.lieuExactAffiche,
            etaTexte: colis.etaTexte ?? "",
            derniereMaj: colis.derniereMaj,
            codeRetrait: colis.codeRetrait,
            etaIA: HistoriquePredictionsIA.suivi(colis.id)?.dernierLibelle
        )
    }
}
