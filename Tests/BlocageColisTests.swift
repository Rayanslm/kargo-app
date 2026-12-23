import XCTest

final class BlocageColisTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_027_200) // 2026-12-23 12:00:00 UTC

    private func makeParcel(
        id: UUID = UUID(),
        nom: String = "Clavier mécanique",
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
            nom: nom,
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
            XCTAssertNil(BlocageColis.detecter(colis: c, now: now), "Ne doit pas déclencher pour : \(titre)")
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

    func testExactFinalStrings() {
        // 1. Douane 2 jours
        let douane2j = makeParcel(
            nom: "Clavier mécanique",
            etapes: [etape(hoursAgo: 52, titre: "Retenu en douane", lieu: "Roissy CDG")]
        )
        let a2 = try! XCTUnwrap(BlocageColis.detecter(colis: douane2j, now: now))
        XCTAssertEqual(a2.episodeKey, "douane")
        XCTAssertEqual(a2.texteCarte, "En douane depuis 2 jours")
        XCTAssertEqual(a2.titreBandeau, "Colis en douane")
        XCTAssertEqual(a2.descriptionBandeau, "Vérifie sur le suivi officiel si un document ou un paiement est demandé.")
        let notifDouane = a2.notificationContenu(nomColis: douane2j.nom)
        XCTAssertEqual(notifDouane.titre, "Colis en douane")
        XCTAssertEqual(notifDouane.corps, "Clavier mécanique est en douane. Vérifie si une démarche est demandée.")

        // 2. Douane 1 jour et < 1 jour
        let douane1j = makeParcel(etapes: [etape(hoursAgo: 26, titre: "Retenu en douane")])
        XCTAssertEqual(BlocageColis.detecter(colis: douane1j, now: now)?.texteCarte, "En douane depuis 1 jour")
        let douane0j = makeParcel(etapes: [etape(hoursAgo: 4, titre: "Retenu en douane")])
        XCTAssertEqual(BlocageColis.detecter(colis: douane0j, now: now)?.texteCarte, "En douane")

        // 3. Sans mouvement 4 jours avec lieu
        let etapeBordeaux = etape(hoursAgo: 98, titre: "Pris en charge par Colissimo", lieu: "Bordeaux")
        let stagn = makeParcel(
            nom: "Baskets retro running",
            etapes: [etapeBordeaux]
        )
        let aStagn = try! XCTUnwrap(BlocageColis.detecter(colis: stagn, now: now))
        let expectedTs = Int(etapeBordeaux.date.timeIntervalSince1970)
        XCTAssertEqual(aStagn.episodeKey, "stagnation|\(expectedTs)")
        XCTAssertEqual(aStagn.texteCarte, "Sans mouvement depuis 4 jours")
        XCTAssertEqual(aStagn.titreBandeau, "Aucun mouvement depuis 4 jours")
        let dateStr = aStagn.dateDerniereEtapeFormatee
        XCTAssertFalse(dateStr.isEmpty)
        XCTAssertEqual(
            aStagn.descriptionBandeau,
            "Dernière étape : Bordeaux, le \(dateStr). Consulte le suivi ou contacte le vendeur."
        )
        XCTAssertEqual(
            aStagn.messageVendeur(numeroSuivi: "6A91827364551"),
            "Bonjour, mon colis 6A91827364551 n'a pas bougé depuis le \(dateStr). Pouvez-vous vérifier auprès du transporteur ? Merci."
        )
        let notifStagn = aStagn.notificationContenu(nomColis: stagn.nom)
        XCTAssertEqual(notifStagn.titre, "Colis sans mouvement")
        XCTAssertEqual(notifStagn.corps, "Baskets retro running n'a pas bougé depuis 4 jours.")

        // 4. Sans mouvement sans lieu + nom vide
        let sansLieu = Colis(
            numeroSuivi: "6A91827364551",
            nom: "   ",
            marchand: "Test",
            transporteurId: "colissimo",
            statut: .inTransit,
            progression: 0.4,
            lieuActuel: "",
            etapes: [etape(hoursAgo: 75, titre: "En transit", lieu: "")]
        )
        let aSansLieu = try! XCTUnwrap(BlocageColis.detecter(colis: sansLieu, now: now))
        XCTAssertEqual(aSansLieu.texteCarte, "Sans mouvement depuis 3 jours")
        XCTAssertEqual(aSansLieu.titreBandeau, "Aucun mouvement depuis 3 jours")
        XCTAssertEqual(
            aSansLieu.descriptionBandeau,
            "Dernière étape le \(aSansLieu.dateDerniereEtapeFormatee). Consulte le suivi ou contacte le vendeur."
        )
        XCTAssertEqual(
            aSansLieu.notificationContenu(nomColis: sansLieu.nom).corps,
            "Ton colis n'a pas bougé depuis 3 jours."
        )
    }

    func testServerNotifiedEpisodeNotDuplicatedByApp() {
        var tracker = BlocageNotificationTracker()
        let ev = etape(hoursAgo: 98, titre: "En transit", lieu: "Bordeaux")
        let key = "stagnation|\(Int(ev.date.timeIntervalSince1970))"
        var parcel = makeParcel(etapes: [ev])
        parcel.episodeBlocageNotifie = key
        XCTAssertEqual(tracker.evaluer(colis: [parcel], now: now).count, 0)
        XCTAssertEqual(tracker.episodesNotifies[parcel.id.uuidString], key)
    }

    func testSharedCustomsLabelTable() throws {
        // Liste commune avec serveur/tests/test_blocking.py (test_shared_customs_label_table).
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("serveur/tests/phrases_douane.json")
        let objet = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let lignes = try XCTUnwrap(objet?["phrases"] as? [[String: Any]])
        let cases: [(String, Bool)] = try lignes.map { ligne in
            (try XCTUnwrap(ligne["texte"] as? String), try XCTUnwrap(ligne["douane"] as? Bool))
        }
        XCTAssertGreaterThanOrEqual(cases.count, 22)
        for (label, expected) in cases {
            let c = makeParcel(etapes: [etape(hoursAgo: 3, titre: label, lieu: "Roissy CDG")])
            let res = BlocageColis.detecter(colis: c, now: now)
            if expected {
                XCTAssertNotNil(res, "Devrait déclencher pour : \(label)")
                XCTAssertEqual(res?.motif, .douane, "Motif .douane attendu pour : \(label)")
            } else {
                XCTAssertNil(res, "Ne doit pas déclencher pour : \(label)")
            }
        }
    }

    func testOuvertureColisDemandee() {
        XCTAssertEqual(OuvertureColisDemandee.suite(present: true, synchroTerminee: false), .ouvrir)
        XCTAssertEqual(OuvertureColisDemandee.suite(present: true, synchroTerminee: true), .ouvrir)
        XCTAssertEqual(OuvertureColisDemandee.suite(present: false, synchroTerminee: false), .conserver)
        XCTAssertEqual(OuvertureColisDemandee.suite(present: false, synchroTerminee: true), .abandonner)
    }
}
