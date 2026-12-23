import XCTest
@testable import Kargo

final class BlocageColisTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_027_200) // 2026-12-23 12:00:00 UTC

    private func makeParcel(
        id: UUID = UUID(),
        statut: StatutColis = .inTransit,
        etapes: [EtapeColis] = [],
        archive: Bool = false,
        estDemo: Bool = false,
        codeRetrait: String? = nil,
        noteRelais: String? = nil,
        transporteurId: String = "cainiao",
        urlSuivi: String? = "https://email-tracker.example/click?id=123"
    ) -> Colis {
        Colis(
            id: id,
            numeroSuivi: "LP00648291045123",
            nom: "Clavier mécanique",
            marchand: "AliExpress",
            transporteurId: transporteurId,
            statut: statut,
            progression: 0.6,
            lieuActuel: "Roissy CDG",
            etapes: etapes,
            urlSuivi: urlSuivi,
            estDemo: estDemo,
            archive: archive,
            dateAjout: now.addingTimeInterval(-200 * 3600),
            derniereMaj: now,
            codeRetrait: codeRetrait,
            noteRelais: noteRelais
        )
    }

    private func etape(hoursAgo: Double, titre: String, detail: String = "", lieu: String = "Roissy CDG", statut: StatutColis = .inTransit) -> EtapeColis {
        EtapeColis(date: now.addingTimeInterval(-hoursAgo * 3600), titre: titre, detail: detail, lieu: lieu, statut: statut)
    }

    func testCustomsHeldFrenchTriggersOnEntry() {
        let c = makeParcel(etapes: [etape(hoursAgo: 2, titre: "Retenu en douane à l'import", detail: "Contrôle douanier")])
        let alerte = BlocageColis.detecter(colis: c, now: now)
        XCTAssertEqual(alerte?.motif, .douane)
        XCTAssertEqual(alerte?.episodeKey, "douane")
        XCTAssertEqual(alerte?.texteCarte, "En douane")
    }

    func testCustomsHeldEnglishTriggers() {
        let c = makeParcel(etapes: [etape(hoursAgo: 50, titre: "Held in customs", detail: "Customs inspection")])
        let alerte = BlocageColis.detecter(colis: c, now: now)
        XCTAssertEqual(alerte?.motif, .douane)
        XCTAssertEqual(alerte?.texteCarte, "En douane depuis 2 jours")
    }

    func testCustomsClearedFrenchAndEnglishExcluded() {
        let clearedTitles = [
            "Dédouanement import terminé",
            "Colis dédouané",
            "Libéré par la douane",
            "Customs cleared",
            "Released from customs",
            "Import customs clearance completed",
        ]
        for titre in clearedTitles {
            let c = makeParcel(etapes: [etape(hoursAgo: 5, titre: titre)])
            XCTAssertNil(BlocageColis.detecter(colis: c, now: now), "Ne doit pas déclencher pour : (titre)")
        }
    }

    func testStagnationJustUnderAndOver72Hours() {
        let under = makeParcel(etapes: [etape(hoursAgo: 71.98, titre: "En transit", lieu: "Lyon")])
        XCTAssertNil(BlocageColis.detecter(colis: under, now: now))

        let over = makeParcel(etapes: [etape(hoursAgo: 72.02, titre: "En transit", lieu: "Lyon")])
        let alerte = BlocageColis.detecter(colis: over, now: now)
        XCTAssertEqual(alerte?.motif, .sansMouvement)
        XCTAssertEqual(alerte?.joursBloque, 3)
        XCTAssertEqual(alerte?.texteCarte, "Sans mouvement depuis 3 jours")
    }

    func testExclusionsDeliveredArchivedOrderedPickupAndInvalidDate() {
        let old = [etape(hoursAgo: 100, titre: "En transit")]
        XCTAssertNil(BlocageColis.detecter(colis: makeParcel(statut: .delivered, etapes: old), now: now))
        XCTAssertNil(BlocageColis.detecter(colis: makeParcel(etapes: old, archive: true), now: now))
        XCTAssertNil(BlocageColis.detecter(colis: makeParcel(statut: .ordered, etapes: old), now: now))
        XCTAssertNil(BlocageColis.detecter(colis: makeParcel(etapes: old, codeRetrait: "482910"), now: now))
        XCTAssertNil(BlocageColis.detecter(colis: makeParcel(statut: .outForDelivery, etapes: old, noteRelais: "Relais Pickup"), now: now))
        XCTAssertNil(BlocageColis.detecter(colis: makeParcel(etapes: []), now: now))

        let invalidDate = [EtapeColis(date: .distantPast, titre: "En transit", detail: "", lieu: "Paris", statut: .inTransit)]
        XCTAssertNil(BlocageColis.detecter(colis: makeParcel(etapes: invalidDate), now: now))
    }

    func testTrackerNoDuplicateAndRearmForStagnationAndCustoms() {
        var tracker = BlocageNotificationTracker()
        let id = UUID()

        // 1. Stagnation -> 1 notif
        let c1 = makeParcel(id: id, etapes: [etape(hoursAgo: 80, titre: "En transit")])
        XCTAssertEqual(tracker.evaluer(colis: [c1], now: now).count, 1)
        // 2. Même étape -> pas de doublon
        XCTAssertEqual(tracker.evaluer(colis: [c1], now: now.addingTimeInterval(3600)).count, 0)
        // 3. Synchro échouée -> pas de notif et n'efface pas l'épisode mémorisé
        XCTAssertEqual(tracker.evaluer(colis: [c1], now: now.addingTimeInterval(7200), synchroReussie: false).count, 0)
        XCTAssertEqual(tracker.evaluer(colis: [c1], now: now.addingTimeInterval(7500), synchroReussie: true).count, 0)
        // 4. Nouvelle étape fraîche -> réarme
        let c2 = makeParcel(id: id, etapes: [etape(hoursAgo: 2, titre: "Arrivé au centre")])
        XCTAssertEqual(tracker.evaluer(colis: [c2], now: now).count, 0)
        // 5. Nouvelle stagnation (80h plus tard) -> 1 notif
        XCTAssertEqual(tracker.evaluer(colis: [c2], now: now.addingTimeInterval(80 * 3600)).count, 1)

        // 6. Douane : deux étapes successives dans un même séjour -> 1 seule notif
        let idDouane = UUID()
        let d1 = makeParcel(id: idDouane, etapes: [etape(hoursAgo: 10, titre: "Retenu en douane")])
        XCTAssertEqual(tracker.evaluer(colis: [d1], now: now).count, 1)
        let d2 = makeParcel(id: idDouane, etapes: [
            etape(hoursAgo: 2, titre: "Contrôle douanier en cours"),
            etape(hoursAgo: 10, titre: "Retenu en douane"),
        ])
        XCTAssertEqual(tracker.evaluer(colis: [d2], now: now).count, 0)
        // Sortie de douane -> réarme
        let d3 = makeParcel(id: idDouane, etapes: [etape(hoursAgo: 1, titre: "Dédouanement terminé")])
        XCTAssertEqual(tracker.evaluer(colis: [d3], now: now).count, 0)
        // Nouveau passage en douane -> 1 notif
        let d4 = makeParcel(id: idDouane, etapes: [etape(hoursAgo: 0.5, titre: "Held in customs")])
        XCTAssertEqual(tracker.evaluer(colis: [d4], now: now).count, 1)

        // 7. Colis démo exclu des notifications
        let demo = makeParcel(etapes: [etape(hoursAgo: 90, titre: "En transit")], estDemo: true)
        XCTAssertEqual(tracker.evaluer(colis: [demo], now: now).count, 0)
    }

    func testOfficialCarrierURLNeverUsesEmailLink() {
        let c = makeParcel(transporteurId: "cainiao", urlSuivi: "https://tracking.email-redirect.example/abc")
        let url = c.urlSuiviTransporteurOfficiel
        XCTAssertNotNil(url)
        XCTAssertTrue(url!.absoluteString.contains("cainiao.com"))
        XCTAssertFalse(url!.absoluteString.contains("email-redirect"))

        let unknown = makeParcel(transporteurId: "other", urlSuivi: "https://tracking.email-redirect.example/abc")
        XCTAssertNil(unknown.urlSuiviTransporteurOfficiel)
    }
}
