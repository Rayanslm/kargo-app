import XCTest

/// Parcours complet Kargo iOS/iPadOS 27 : onglets natifs, recherche, Réglages en feuille,
/// menu Filtrer et trier, défilement, captures PNG et métriques indicatives de lancement/défilement.
final class KargoUITests: XCTestCase {
    var app: XCUIApplication!
    let dossier: String = ProcessInfo.processInfo.environment["CAPTURES_DIR"] ?? NSTemporaryDirectory()

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments += ["--uitest", "--ui-testing"]
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 20)
        sleep(2)
    }

    private func capture(_ nom: String) {
        sleep(2)
        let shot = XCUIScreen.main.screenshot()
        let url = URL(fileURLWithPath: dossier).appendingPathComponent("kargo-\(nom).png")
        try? FileManager.default.createDirectory(atPath: dossier, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: url)
        let att = XCTAttachment(screenshot: shot); att.name = nom; att.lifetime = .keepAlways; add(att)
    }

    private func onglet(_ nom: String) {
        let b = app.tabBars.buttons[nom]
        if b.waitForExistence(timeout: 8) {
            b.tap()
            sleep(2)
            return
        }
        let searchTab = app.tabBars.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", nom)).firstMatch
        XCTAssertTrue(searchTab.waitForExistence(timeout: 6), "Onglet \(nom) absent")
        searchTab.tap()
        sleep(2)
    }

    private func assertTabBarStable(_ contexte: String) {
        let colis = app.tabBars.buttons["Colis"]
        XCTAssertTrue(colis.waitForExistence(timeout: 5), "Tab bar absente (\(contexte))")
        for _ in 0..<3 {
            usleep(250_000)
            XCTAssertTrue(app.tabBars.firstMatch.exists, "Tab bar a disparu (\(contexte))")
        }
    }

    func testParcoursComplet() throws {
        // 1. Colis : liste native par échéance + menu Filtrer et trier
        onglet("Colis")
        capture("01-colis-haut")
        let menuFiltre = app.buttons["Filtrer et trier"].firstMatch
        if menuFiltre.waitForExistence(timeout: 5) {
            menuFiltre.tap()
            sleep(1)
            capture("02-menu-filtrer")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2)).tap()
            sleep(1)
        } else {
            XCTFail("Menu Filtrer et trier introuvable")
        }
        app.swipeUp()
        capture("03-colis-bas")
        app.swipeDown(); app.swipeDown()

        // 2. Fiche colis : ouverture, défilement, retour
        let cellule = app.cells.firstMatch.exists ? app.cells.firstMatch : app.collectionViews.buttons.firstMatch
        if cellule.waitForExistence(timeout: 5) {
            cellule.tap()
            sleep(2)
            capture("04-fiche-haut")
            app.swipeUp(); app.swipeUp(); app.swipeUp()
            capture("05-fiche-bas")
            let retour = app.navigationBars.buttons.element(boundBy: 0)
            if retour.exists { retour.tap() } else { app.swipeRight() }
            sleep(1)
            assertTabBarStable("retour depuis la fiche")
        } else {
            XCTFail("Aucun colis à ouvrir")
        }

        // 3. Carte
        onglet("Carte")
        sleep(3)
        capture("06-carte")
        onglet("Colis")
        assertTabBarStable("Carte → Colis")

        // 4. Archives
        onglet("Archives")
        capture("07-archives")

        // 5. Recherche (Tab role: .search)
        onglet("Recherche")
        let champRech = app.searchFields.firstMatch
        if champRech.waitForExistence(timeout: 5) {
            champRech.tap()
            champRech.typeText("Colis")
        }
        capture("08-recherche")

        // 6. Réglages (feuille depuis le bouton engrenage en haut à gauche)
        onglet("Colis")
        let reglages = app.buttons["Réglages"].firstMatch
        if reglages.waitForExistence(timeout: 5) {
            reglages.tap()
            sleep(2)
            capture("09-reglages")
            let fermer = app.buttons["Fermer"].firstMatch
            if fermer.waitForExistence(timeout: 5) { fermer.tap(); sleep(1) }
        } else {
            XCTFail("Bouton Réglages introuvable")
        }

        // 7. Ajouter un colis + sélecteur de transporteurs
        let plus = app.buttons["Ajouter un colis"].firstMatch
        if plus.waitForExistence(timeout: 5) {
            plus.tap()
            sleep(2)
            let champ = app.textFields.firstMatch
            if champ.waitForExistence(timeout: 5) { champ.tap(); champ.typeText("DOFR9011039786805HD") }
            capture("10-ajouter")
            let picker = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Transporteur' OR label CONTAINS[c] 'Cainiao'")).firstMatch
            if picker.exists {
                picker.tap()
                sleep(2)
                capture("11-transporteurs")
            }
        } else {
            XCTFail("Bouton Ajouter un colis introuvable")
        }
    }

    func testPerformancesLancement() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }

    func testPerformancesDefilement() throws {
        let liste = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        guard liste.waitForExistence(timeout: 10) else {
            XCTFail("Liste Colis introuvable pour la mesure de défilement")
            return
        }
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric]) {
            liste.swipeUp(velocity: .fast)
            liste.swipeDown(velocity: .fast)
        }
    }
}
