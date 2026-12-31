import Foundation
import WatchConnectivity

@MainActor
final class KargoWatchConnectivityManager: NSObject, WCSessionDelegate {
    static let shared = KargoWatchConnectivityManager()

    private var session: WCSession?

    private override init() {
        super.init()
    }

    func activer() {
        guard WCSession.isSupported() else { return }
        let current = WCSession.default
        current.delegate = self
        session = current
        if current.activationState == .notActivated {
            current.activate()
        } else if current.activationState == .activated {
            transmettre(WidgetSnapshot.charger())
        }
    }

    func synchroniser(_ snapshot: WidgetSnapshot) {
        guard WCSession.isSupported() else { return }
        if session == nil { activer() }
        transmettre(snapshot)
    }

    private func transmettre(_ snapshot: WidgetSnapshot) {
        guard let session, session.activationState == .activated,
              session.isPaired, session.isWatchAppInstalled else { return }

        let payload = KargoWatchPayload(
            updatedAt: snapshot.misAJour,
            activeCount: snapshot.nbActifs,
            deliveredCount: snapshot.nbLivres,
            parcels: snapshot.items.prefix(5).map { item in
                KargoWatchParcel(
                    id: item.id,
                    name: item.nom,
                    carrier: item.transporteur,
                    status: item.statutRaw,
                    statusLabel: item.statutLibelle,
                    progress: min(1, max(0, item.progression)),
                    location: item.lieu,
                    eta: item.etaIA ?? item.eta,
                    pickupCode: item.codeRetrait,
                    carrierId: item.transporteur.lowercased().filter { $0.isLetter || $0.isNumber },
                    carrierName: item.transporteur,
                    pickupDeadline: item.dateLimiteRetrait?.formatted(date: .abbreviated, time: .omitted),
                    updatedAt: snapshot.misAJour,
                    pickupMode: {
                        let source = (item.relaisAdresse ?? "").lowercased()
                        if source.contains("locker") || source.contains("consigne") { return "Locker" }
                        if item.relaisLatitude != nil || item.relaisLongitude != nil || item.codeRetrait != nil { return "Point relais" }
                        return "Domicile"
                    }(),
                    relayLatitude: item.relaisLatitude,
                    relayLongitude: item.relaisLongitude
                )
            }
        )
        guard let data = try? JSONEncoder().encode(payload) else { return }
        do {
            try session.updateApplicationContext(["payload": data])
        } catch {
            // La prochaine synchronisation renverra le dernier snapshot.
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        Task { @MainActor [weak self] in
            self?.transmettre(WidgetSnapshot.charger())
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        guard session.isPaired, session.isWatchAppInstalled else { return }
        Task { @MainActor [weak self] in
            self?.transmettre(WidgetSnapshot.charger())
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
