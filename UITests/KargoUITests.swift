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
        // 1. Page d'accueil uniforme (Hero Carte MapKit plein écran façon Apple TV + liste sobre)
        onglet("Colis")
        sleep(2)
        XCTAssertFalse(app.buttons["Relais"].exists, "La barre de catégories a dû être supprimée en Kargo 2.0")
        capture("01-accueil-hero")

        // 1b. Test du vrai swipe horizontal sur le Hero Carte MapKit (TabView paginé)
        let compteur1 = app.staticTexts["1/3"].firstMatch
        if compteur1.waitForExistence(timeout: 4) {
            let depart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.34))
            let arrivee = app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.34))
            depart.press(forDuration: 0.05, thenDragTo: arrivee)
            sleep(2)
            capture("01b-accueil-hero-swipe")
            let compteur2 = app.staticTexts["2/3"].firstMatch
            XCTAssertTrue(compteur2.waitForExistence(timeout: 4), "Le compteur 2/3 doit apparaître après swipeLeft sur le Hero")
            arrivee.press(forDuration: 0.05, thenDragTo: depart)
            sleep(1)
        }

        // 1c. Scroll jusqu'en bas de liste : vérifier que le dernier contenu reste accessible au-dessus de la Tab Bar
        app.swipeUp()
        app.swipeUp()
        usleep(500_000)
        capture("02-accueil-liste")
        let tabBar = app.tabBars.firstMatch
        let banniereDemo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'démonstration'")).firstMatch
        if banniereDemo.exists && tabBar.exists {
            XCTAssertLessThan(
                banniereDemo.frame.maxY,
                tabBar.frame.minY + 6,
                "Le dernier élément de la liste ne doit pas rester bloqué sous la Tab Bar (maxY=\(banniereDemo.frame.maxY), tabBar.minY=\(tabBar.frame.minY))"
            )
        }
        app.swipeDown()
        app.swipeDown()
        app.swipeDown()

        // 2. Statistiques depuis la barre supérieure de Colis
        let btnStats = app.buttons["Statistiques"].firstMatch
        if btnStats.waitForExistence(timeout: 4) {
            btnStats.tap()
            sleep(1)
            capture("07-stats")
            let retour = app.navigationBars.buttons.element(boundBy: 0)
            if retour.exists { retour.tap() } else { app.swipeRight() }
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
        let btnGmail = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Boîte Gmail'")).firstMatch
        if btnGmail.waitForExistence(timeout: 4) {
            btnGmail.tap()
            sleep(1)
            capture("09b-gmail")
            let retourGmail = app.navigationBars.buttons.element(boundBy: 0)
            if retourGmail.exists { retourGmail.tap() } else { app.swipeRight() }
            usleep(500_000)
        }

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

    /// Vérification visuelle et structurelle en mode Sombre (Accueil, Carte, Fiche POD, Gmail) + Dynamic Type agrandi.
    func testModeSombreEtDynamicType() throws {
        // 1. Mode Sombre : Accueil Hero + Swipe Hero + Carte + Gmail
        lancer(argumentsSupplementaires: ["--force-appearance", "dark"])
        onglet("Colis")
        sleep(2)
        capture("12-accueil-sombre")

        let depart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.34))
        let arrivee = app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.34))
        depart.press(forDuration: 0.05, thenDragTo: arrivee)
        sleep(2)
        capture("12b-accueil-sombre-swipe")

        onglet("Carte")
        sleep(2)
        capture("14-carte-sombre")

        onglet("Réglages")
        let btnGmail = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Boîte Gmail'")).firstMatch
        if btnGmail.waitForExistence(timeout: 4) {
            btnGmail.tap()
            sleep(1)
            capture("15-gmail-sombre")
        }

        // 2. Mode Sombre : Fiche colis POD
        lancer(argumentsSupplementaires: ["--screenshot-tab", "detail", "--force-appearance", "dark"])
        sleep(2)
        capture("13-fiche-sombre")

        // 3. Dynamic Type agrandi (Accessibilité) sur l'accueil
        lancer(argumentsSupplementaires: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityMedium"])
        onglet("Colis")
        sleep(2)
        capture("16-accueil-dynamic-type")
    }
}
