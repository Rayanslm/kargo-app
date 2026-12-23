import XCTest
@testable import KargoTV

@MainActor
final class KargoTVTests: XCTestCase {
    func testSortActiveOrder_TodayAndPickupFirst_ThenCustoms_ThenStagnation_ThenTransit() {
        let now = Date()
        func h(_ hoursAgo: Double) -> Date { now.addingTimeInterval(-hoursAgo * 3600) }

        let transit = Colis(
            numeroSuivi: "TR001",
            nom: "Transit normal",
            marchand: "Shop",
            transporteurId: "colissimo",
            statut: .inTransit,
            progression: 0.5,
            lieuActuel: "Lyon",
            etapes: [EtapeColis(date: h(5), titre: "En transit", detail: "", lieu: "Lyon", statut: .inTransit)],
            dateLivraisonEstimee: now.addingTimeInterval(3 * 86400)
        )

        let customs = Colis(
            numeroSuivi: "DOU001",
            nom: "Colis en douane",
            marchand: "Shop",
            transporteurId: "colissimo",
            statut: .inTransit,
            progression: 0.4,
            lieuActuel: "Douane Roissy",
            etapes: [EtapeColis(date: h(30), titre: "En cours de dédouanement", detail: "Retenu en douane", lieu: "Roissy", statut: .inTransit)],
            dateLivraisonEstimee: now.addingTimeInterval(5 * 86400)
        )

        let stagnant = Colis(
            numeroSuivi: "STG001",
            nom: "Colis stagnant",
            marchand: "Shop",
            transporteurId: "dpd",
            statut: .inTransit,
            progression: 0.4,
            lieuActuel: "Hambourg",
            etapes: [EtapeColis(date: h(80), titre: "Tri plateforme", detail: "", lieu: "Hambourg", statut: .inTransit)],
            dateLivraisonEstimee: now.addingTimeInterval(2 * 86400)
        )

        let pickupToday = Colis(
            numeroSuivi: "REL001",
            nom: "Colis point relais",
            marchand: "Decathlon",
            transporteurId: "mondialrelay",
            statut: .outForDelivery,
            progression: 0.9,
            lieuActuel: "Relais Lyon",
            etapes: [EtapeColis(date: h(1), titre: "Disponible en point relais", detail: "", lieu: "Lyon", statut: .outForDelivery)],
            codeRetrait: "123456",
            dateLivraisonEstimee: now
        )

        let sorted = TVStore.sortActiveForTV([transit, stagnant, customs, pickupToday], maintenant: now)
        XCTAssertEqual(sorted.map(\.numeroSuivi), ["REL001", "DOU001", "STG001", "TR001"])
    }

    func testBlocageDetection_CustomsTakesPriorityOverStagnation() {
        let now = Date()
        let parcel = Colis(
            numeroSuivi: "CY999",
            nom: "Audio",
            marchand: "Audio",
            transporteurId: "colissimo",
            statut: .inTransit,
            progression: 0.5,
            lieuActuel: "Douane Roissy",
            etapes: [EtapeColis(date: now.addingTimeInterval(-90 * 3600), titre: "Contrôle douane import", detail: "", lieu: "Roissy", statut: .inTransit)]
        )
        let blocage = TVBlocageColis.detecter(pour: parcel, maintenant: now)
        if case .douane = blocage {
            // expected
        } else {
            XCTFail("Expected customs blockage, got \(String(describing: blocage))")
        }
    }

    func testStatusChangeDetection() {
        let old = Colis(
            numeroSuivi: "LP123456",
            nom: "Clavier",
            marchand: "AliExpress",
            transporteurId: "cainiao",
            statut: .inTransit,
            progression: 0.6,
            lieuActuel: "Roissy",
            etapes: []
        )
        var updated = old
        updated.statut = .outForDelivery
        updated.lieuActuel = "Paris 11e"

        let alerts = TVStore.detectStatusAlerts(previous: [old], updated: [updated])
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts.first?.nouveauStatut, .outForDelivery)
        XCTAssertEqual(alerts.first?.ancienStatut, .inTransit)
    }

    func testBatchChunkingRespectsServerLimitOf30() {
        let items = Array(1...65)
        let chunks = TVTrackingClient.chunkItems(items)
        XCTAssertEqual(chunks.count, 3)
        XCTAssertEqual(chunks[0].count, 30)
        XCTAssertEqual(chunks[1].count, 30)
        XCTAssertEqual(chunks[2].count, 5)
    }

    func testSixDigitCodeFormatting() {
        XCTAssertEqual(TVStore.formatSixDigitCode("482916"), "482 916")
    }

    func testPairingStartResponseDecodingAndQRFormat() throws {
        let json = #"{"id":"pair-abc","code":"482916","device_secret":"sec_xyz_123","expires_in":300}"#
        let decoded = try JSONDecoder().decode(TVPairStartResponse.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.id, "pair-abc")
        XCTAssertEqual(decoded.code, "482916")
        XCTAssertEqual(decoded.device_secret, "sec_xyz_123")
        XCTAssertEqual(decoded.expires_in, 300)
    }

    func testTopShelfSnapshotRoundTrip() throws {
        let snap = TVTopShelfSnapshot(
            updatedAt: Date(timeIntervalSince1970: 1_766_000_000),
            activeCount: 2,
            alertCount: 1,
            items: [
                TVTopShelfParcelItem(
                    id: "1",
                    numeroSuivi: "MR123",
                    nom: "Veste",
                    marchand: "Decathlon",
                    transporteurNom: "Mondial Relay",
                    statutRaw: "out_for_delivery",
                    statutLibelle: "En livraison",
                    etaTexte: "Aujourd'hui",
                    lieuActuel: "Lyon",
                    progression: 0.9
                )
            ]
        )
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let data = try enc.encode(snap)
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let decoded = try dec.decode(TVTopShelfSnapshot.self, from: data)
        XCTAssertEqual(decoded.items.count, 1)
        XCTAssertEqual(decoded.items.first?.numeroSuivi, "MR123")
    }
}
