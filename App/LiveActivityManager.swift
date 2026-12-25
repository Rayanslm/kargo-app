import Observation
import ActivityKit
import Foundation

@MainActor
@Observable
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    var colisEpingleId: String?
    private static let dureeMaxLiveActivity: TimeInterval = 8 * 3600
    private static let debutActivitiesKey = "kargo_live_activity_started_v1"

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
            colisId: Self.borner(colis.id.uuidString, max: 64),
            marchand: Self.borner(colis.marchand, max: 60),
            numeroSuivi: Self.borner(colis.numeroSuivi, max: 48)
        )
        let state = makeContentState(colis)
        do {
            _ = try Activity.request(
                attributes: attrs,
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(3600)),
                pushType: nil
            )
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.debutActivitiesKey)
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
        if colisEpingleId == nil {
            UserDefaults.standard.removeObject(forKey: Self.debutActivitiesKey)
        }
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
        let debut = UserDefaults.standard.double(forKey: Self.debutActivitiesKey)
        if debut > 0 && Date().timeIntervalSince1970 - debut > Self.dureeMaxLiveActivity {
            await desepingler(colisId: colis.id.uuidString)
            return
        }
        let state = makeContentState(colis)
        for act in Activity<KargoActivityAttributes>.activities where act.attributes.colisId == colis.id.uuidString {
            await act.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(3600)))
        }
    }

    func rafraichirToutes(colis liste: [Colis]) async {
        for act in Activity<KargoActivityAttributes>.activities {
            guard let c = liste.first(where: { $0.id.uuidString == act.attributes.colisId }) else {
                await act.end(nil, dismissalPolicy: .immediate)
                continue
            }
            await mettreAJour(colis: c)
        }
        rafraichirEtat()
    }

    private static func borner(_ s: String, max: Int) -> String {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > max else { return trimmed }
        return String(trimmed.prefix(max))
    }

    private static func bornerOpt(_ s: String?, max: Int) -> String? {
        guard let s else { return nil }
        let b = borner(s, max: max)
        return b.isEmpty ? nil : b
    }

    private func makeContentState(_ colis: Colis) -> KargoActivityAttributes.ContentState {
        let prog = colis.progression.isFinite ? min(max(colis.progression, 0.0), 1.0) : 0.0
        let dernierTitre = colis.etapes.sorted { $0.date > $1.date }.first?.titre
        return KargoActivityAttributes.ContentState(
            nom: Self.borner(colis.nom, max: 80),
            transporteurNom: Self.borner(colis.transporteur.nom, max: 40),
            symbole: Self.borner(colis.transporteur.symbole, max: 40),
            statutRaw: colis.statut.rawValue,
            statutLibelle: Self.borner(colis.statut.libelle, max: 32),
            progression: prog,
            lieuActuel: Self.borner(colis.lieuExactAffiche, max: 120),
            etaTexte: Self.borner(colis.etaTexte ?? "", max: 48),
            derniereMaj: colis.derniereMaj,
            codeRetrait: KargoReglagesPartages.masquerPinVerrouille ? nil : Self.bornerOpt(colis.codeRetrait, max: 24),
            etaIA: Self.bornerOpt(HistoriquePredictionsIA.suivi(colis.id)?.dernierLibelle, max: 48),
            dernierEvenement: Self.bornerOpt(dernierTitre, max: 96)
        )
    }
}
