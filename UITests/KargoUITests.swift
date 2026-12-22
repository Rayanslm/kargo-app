import XCTest

/// Parcours complet de Kargo : défilement de chaque page, captures PNG et stabilité de la tab bar Liquid Glass.
final class KargoUITests: XCTestCase {
    var app: XCUIApplication!
    let dossier: String = ProcessInfo.processInfo.environment["CAPTURES_DIR"] ?? NSTemporaryDirectory()

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments += ["--uitest", "--ui-testing"]
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 20)
        sleep(3)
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
        XCTAssertTrue(b.waitForExistence(timeout: 10), "Onglet \(nom) absent")
        b.tap()
        sleep(2)
    }

    private func assertTabBarStable(_ contexte: String) {
        let colis = app.tabBars.buttons["Colis"]
        XCTAssertTrue(colis.waitForExistence(timeout: 5), "Tab bar absente (\(contexte))")
        XCTAssertTrue(colis.isHittable, "Tab bar non cliquable (\(contexte))")
        // Contrôle répété : aucune disparition transitoire juste après le retour.
        for _ in 0..<4 { usleep(250_000); XCTAssertTrue(app.tabBars.firstMatch.exists, "Tab bar a disparu (\(contexte))") }
    }

    func testParcoursComplet() throws {
        // 1. Colis : haut, filtres, bas
        onglet("Colis")
        capture("01-colis-haut")
        for nom in ["En cours", "Relais", "Livrés", "Retours", "Tous"] {
            let p = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", nom)).firstMatch
            if p.exists && p.isHittable { p.tap(); usleep(500_000) }
        }
        capture("02-colis-filtres")
        app.swipeUp(); app.swipeUp()
        capture("03-colis-bas")
        app.swipeDown(); app.swipeDown(); app.swipeDown()

        // 2. Fiche colis : ouverture, défilement, retour
        let cellule = app.cells.firstMatch.exists ? app.cells.firstMatch : app.collectionViews.buttons.firstMatch
        if cellule.waitForExistence(timeout: 5) {
            cellule.tap()
            sleep(2)
            capture("04-fiche-haut")
            app.swipeUp(); app.swipeUp(); app.swipeUp()
            capture("05-fiche-bas")
            assertTabBarStable("fiche ouverte")
            let retour = app.navigationBars.buttons.element(boundBy: 0)
            if retour.exists { retour.tap() } else { app.swipeRight() }
            sleep(1)
            assertTabBarStable("retour depuis la fiche")
        } else {
            XCTFail("Aucun colis à ouvrir")
        }

        // 3. Carte : capture + aucune bulle sous la barre d'état
        onglet("Carte")
        sleep(4)
        capture("06-carte")
        for el in app.otherElements.matching(NSPredicate(format: "label CONTAINS[c] 'Relais' OR label CONTAINS[c] 'rue'")).allElementsBoundByIndex.prefix(20) where el.exists {
            XCTAssertGreaterThanOrEqual(el.frame.minY, 59, "Élément sous la barre d'état : \(el.label)")
        }
        onglet("Colis")
        assertTabBarStable("Carte → Colis")

        // 4. Archives
        onglet("Archives")
        capture("07-archives")

        // 5. Réglages
        onglet("Réglages")
        capture("08-reglages-haut")
        for _ in 0..<5 { app.swipeUp() }
        capture("09-reglages-bas")

        // 6. Ajouter un colis + sélecteur de transporteurs
        onglet("Colis")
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
                let recherche = app.searchFields.firstMatch
                if recherche.waitForExistence(timeout: 5) { recherche.tap(); recherche.typeText("Cainiao") }
                capture("11-transporteurs")
            } else {
                XCTFail("Sélecteur de transporteurs introuvable")
            }
        } else {
            XCTFail("Bouton Ajouter un colis introuvable")
        }
    }
}
