import XCTest

/// Parcours complet de Kargo 2.0 : page d'accueil unifiée (tri intelligent), fiche, carte, archives, réglages et ajout.
final class KargoUITests: XCTestCase {
    var app: XCUIApplication!
    let dossier: String = ProcessInfo.processInfo.environment["CAPTURES_DIR"] ?? "/tmp/kargo-previews"

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func lancer(argumentsSupplementaires: [String] = []) {
        app = XCUIApplication()
        app.launchArguments += ["--uitest", "--ui-testing"] + argumentsSupplementaires
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 20)
        usleep(700_000)
    }

    private func capture(_ nom: String) {
        usleep(500_000)
        let shot = XCUIScreen.main.screenshot()
        let url = URL(fileURLWithPath: dossier).appendingPathComponent("kargo-\(nom).png")
        try? FileManager.default.createDirectory(atPath: dossier, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: url)
        let att = XCTAttachment(screenshot: shot)
        att.name = nom
        att.lifetime = .keepAlways
        add(att)
    }

    private func onglet(_ nom: String) {
        let b = app.tabBars.buttons[nom]
        XCTAssertTrue(b.waitForExistence(timeout: 10), "Onglet \(nom) absent")
        b.tap()
        usleep(500_000)
    }

    private func assertTabBarStable(_ contexte: String) {
        let colis = app.tabBars.buttons["Colis"]
        XCTAssertTrue(colis.waitForExistence(timeout: 5), "Tab bar absente (\(contexte))")
        XCTAssertTrue(colis.isHittable, "Tab bar non cliquable (\(contexte))")
        for _ in 0..<4 {
            usleep(250_000)
            XCTAssertTrue(app.tabBars.firstMatch.exists, "Tab bar a disparu (\(contexte))")
        }
    }

    func testParcoursComplet() throws {
        lancer()
        // 1. Page d'accueil uniforme (aucune barre de catégories, tri intelligent par priorité)
        onglet("Colis")
        XCTAssertFalse(app.buttons["Relais"].exists, "La barre de catégories a dû être supprimée en Kargo 2.0")
        capture("01-accueil-hero")
        app.swipeUp()
        capture("02-accueil-liste")
        app.swipeDown()
        app.swipeDown()

        // 2. Statistiques depuis la barre supérieure de Colis
        let btnStats = app.buttons["Statistiques"].firstMatch
        if btnStats.waitForExistence(timeout: 4) {
            btnStats.tap()
            sleep(1)
            capture("07-stats")
            let fermer = app.buttons["Fermer"].firstMatch
            if fermer.exists { fermer.tap() } else { app.swipeDown() }
            sleep(1)
        }

        // 3. Carte : aucune bulle sous la barre d'état
        onglet("Carte")
        sleep(2)
        capture("06-carte")
        for el in app.otherElements.matching(NSPredicate(format: "label CONTAINS[c] 'Relais' OR label CONTAINS[c] 'rue'")).allElementsBoundByIndex.prefix(20) where el.exists {
            XCTAssertGreaterThanOrEqual(el.frame.minY, 59, "Élément sous la barre d'état : \(el.label)")
        }
        onglet("Colis")
        assertTabBarStable("Carte → Colis")

        // 4. Archives
        onglet("Archives")
        capture("08-archives")

        // 5. Réglages
        onglet("Réglages")
        capture("09-reglages")

        // 6. Ajouter un colis + sélecteur de 73 transporteurs
        onglet("Colis")
        let plus = app.buttons["Ajouter un colis"].firstMatch
        if plus.waitForExistence(timeout: 5) {
            plus.tap()
            sleep(1)
            let champ = app.textFields.firstMatch
            if champ.waitForExistence(timeout: 5) {
                champ.tap()
                champ.typeText("DOFR9011039786805HD")
            }
            capture("10-ajouter")
            let picker = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Transporteur' OR label CONTAINS[c] 'Cainiao'")).firstMatch
            if picker.exists {
                picker.tap()
                sleep(1)
                let recherche = app.searchFields.firstMatch
                if recherche.waitForExistence(timeout: 5) {
                    recherche.tap()
                    recherche.typeText("Cainiao")
                }
                capture("11-transporteurs")
            } else {
                XCTFail("Sélecteur de transporteurs introuvable")
            }
        } else {
            XCTFail("Bouton Ajouter un colis introuvable")
        }
    }

    /// Capture directe de la fiche colis Chronopost (Coffre-fort Retrait QR/PIN + Photo du transporteur POD + Comparatif ETA vs IA + Timeline).
    func testPreviewFicheColisPOD() throws {
        lancer(argumentsSupplementaires: ["--screenshot-tab", "detail"])
        sleep(2)
        capture("03-fiche-retrait")
        app.swipeUp()
        sleep(1)
        capture("04-fiche-pod")
        app.swipeUp()
        sleep(1)
        capture("05-fiche-timeline")
        assertTabBarStable("fiche POD ouverte")
        let retour = app.navigationBars.buttons.element(boundBy: 0)
        if retour.exists { retour.tap() } else { app.swipeRight() }
        sleep(1)
        assertTabBarStable("retour depuis fiche POD")
    }
}
