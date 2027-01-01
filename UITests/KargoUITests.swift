import XCTest
import UIKit

/// Passe express d'aperçus Xcode 27 / iOS 27 Simulator (Clair & Sombre) — Hero Carte Apple TV, swipe, liste, fiche, carte, réglages et Gmail.
final class KargoUITests: XCTestCase {
    var app: XCUIApplication!
    let dossier: String = ProcessInfo.processInfo.environment["CAPTURES_DIR"] ?? "/tmp/kargo-previews"

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func lancer(argumentsSupplementaires: [String] = []) {
        app = XCUIApplication()
        app.launchArguments += ["--uitest", "--ui-testing", "-UITesting"] + argumentsSupplementaires
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 15)
        sleep(2)
    }

    /// Refuse une capture si la zone utile est vide/noire/blanche : les tests d'accessibilité seuls
    /// ne détectent pas un écran dont toute l'interface a disparu pendant le scroll.
    private func verifierContenuVisuel(_ image: UIImage, nom: String) {
        guard let cg = image.cgImage,
              let data = cg.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else {
            XCTFail("Impossible d'analyser la capture \(nom).")
            return
        }
        let largeur = cg.width
        let hauteur = cg.height
        let octetsPixel = max(1, cg.bitsPerPixel / 8)
        let pasX = max(1, largeur / 24)
        let pasY = max(1, hauteur / 24)
        var couleurs = Set<Int>()
        for y in stride(from: hauteur / 6, to: hauteur * 5 / 6, by: pasY) {
            for x in stride(from: largeur / 10, to: largeur * 9 / 10, by: pasX) {
                let offset = y * cg.bytesPerRow + x * octetsPixel
                guard offset + 2 < CFDataGetLength(data) else { continue }
                let r = Int(bytes[offset] >> 4)
                let g = Int(bytes[offset + 1] >> 4)
                let b = Int(bytes[offset + 2] >> 4)
                couleurs.insert((r << 8) | (g << 4) | b)
            }
        }
        XCTAssertGreaterThan(
            couleurs.count,
            6,
            "Capture \(nom) invalide : la zone centrale est vide ou presque uniforme (\(couleurs.count) couleurs distinctes)."
        )
    }

    private func verifierDynamicIsland(_ image: UIImage, developpee: Bool, nom: String) {
        guard let cg = image.cgImage,
              let data = cg.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else {
            XCTFail("Impossible d'analyser la Dynamic Island : \(nom).")
            return
        }
        let largeur = cg.width
        let hauteur = cg.height
        let octetsPixel = max(1, cg.bitsPerPixel / 8)
        let xDebut = Int(Double(largeur) * (developpee ? 0.05 : 0.34))
        let xFin = Int(Double(largeur) * (developpee ? 0.95 : 0.66))
        let yDebut = Int(Double(hauteur) * 0.015)
        let yFin = Int(Double(hauteur) * (developpee ? 0.075 : 0.065))
        let pasX = max(1, (xFin - xDebut) / 80)
        let pasY = max(1, (yFin - yDebut) / 24)
        var pixelsVisibles = 0
        for y in stride(from: yDebut, to: yFin, by: pasY) {
            for x in stride(from: xDebut, to: xFin, by: pasX) {
                let offset = y * cg.bytesPerRow + x * octetsPixel
                guard offset + 2 < CFDataGetLength(data) else { continue }
                if max(max(bytes[offset], bytes[offset + 1]), bytes[offset + 2]) > 70 {
                    pixelsVisibles += 1
                }
            }
        }
        XCTAssertGreaterThan(pixelsVisibles, 12, "Dynamic Island \(nom) vide : aucun contenu du transporteur/statut n'est rendu.")
    }

    private func capture(_ nom: String, dynamicIslandDeveloppee: Bool? = nil) {
        usleep(450_000)
        let shot = XCUIScreen.main.screenshot()
        verifierContenuVisuel(shot.image, nom: nom)
        if let dynamicIslandDeveloppee {
            verifierDynamicIsland(shot.image, developpee: dynamicIslandDeveloppee, nom: nom)
        }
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
        if b.waitForExistence(timeout: 8) {
            b.tap()
            usleep(600_000)
        }
    }

    private func verifierTitreHeroSansChevauchement(maxHauteurPanneau: CGFloat = 280) {
        let entete = app.descendants(matching: .any).matching(identifier: "home-header-title").firstMatch
        let titreColis = app.buttons["hero-parcel-title"]
        let badgeHero = app.descendants(matching: .any).matching(identifier: "hero-status-pill").firstMatch
        let panneau = app.descendants(matching: .any).matching(identifier: "hero-compact-panel").firstMatch
        let prediction = app.descendants(matching: .any).matching(identifier: "hero-prediction-inline").firstMatch
        let progression = app.descendants(matching: .any).matching(identifier: "hero-progress-rail").firstMatch
        let actualiser = app.buttons["hero-prediction-refresh"]
        let ouvrir = app.buttons["hero-open-parcel"]
        XCTAssertTrue(entete.waitForExistence(timeout: 10), "Le titre de l’accueil doit être présent.")
        XCTAssertTrue(titreColis.waitForExistence(timeout: 10), "Le titre du colis Hero doit être présent.")
        XCTAssertTrue(badgeHero.waitForExistence(timeout: 10), "Le badge de statut Hero doit être présent.")
        XCTAssertTrue(badgeHero.label.localizedCaseInsensitiveContains("statut"), "VoiceOver doit annoncer explicitement le statut du colis.")
        XCTAssertTrue(panneau.waitForExistence(timeout: 10), "Le panneau compact Hero doit être accessible en entier.")
        XCTAssertTrue(prediction.waitForExistence(timeout: 10), "L’estimation IA compacte doit rester accessible en clair et en sombre.")
        XCTAssertTrue(prediction.label.localizedCaseInsensitiveContains("estimation de livraison"), "VoiceOver doit garder un résumé d’estimation même si le calcul est encore en cours.")
        XCTAssertTrue(progression.waitForExistence(timeout: 10), "L’indicateur de progression compact doit rester accessible en clair et en sombre.")
        XCTAssertTrue(progression.label.localizedCaseInsensitiveContains("progression"), "VoiceOver doit annoncer l’indicateur de progression.")
        XCTAssertTrue(actualiser.waitForExistence(timeout: 10), "L’action d’actualisation de l’estimation doit rester accessible.")
        XCTAssertTrue(ouvrir.waitForExistence(timeout: 10), "Le CTA Ouvrir doit rester accessible.")
        XCTAssertFalse(entete.frame.intersects(titreColis.frame), "Le titre de l’accueil ne doit pas chevaucher le texte du colis.")
        XCTAssertGreaterThanOrEqual(badgeHero.frame.minY, entete.frame.maxY + 32, "Le panneau Hero inférieur doit rester nettement séparé du titre de l’accueil.")
        XCTAssertLessThanOrEqual(panneau.frame.height, maxHauteurPanneau, "Le panneau d’accueil doit respecter le plafond correspondant à sa taille Dynamic Type.")
        XCTAssertTrue(titreColis.label.contains(","), "L’étiquette VoiceOver doit inclure le nom du colis et sa ligne de métadonnées.")
        XCTAssertLessThanOrEqual(progression.frame.maxY, panneau.frame.maxY + 1, "Le rail doit rester dans le panneau compact.")
        XCTAssertTrue(actualiser.isHittable, "L’actualisation doit rester utilisable en clair comme en sombre.")
        XCTAssertLessThanOrEqual(actualiser.frame.maxY, panneau.frame.maxY + 1, "L’actualisation doit rester dans le panneau compact.")
        XCTAssertTrue(ouvrir.isHittable, "Le CTA Ouvrir doit rester utilisable en clair comme en sombre.")
        XCTAssertLessThanOrEqual(ouvrir.frame.maxY, panneau.frame.maxY + 1, "Le CTA doit rester dans le panneau Hero.")
    }

    /// 1. Parcours express Mode Clair : Hero Map + swipe 2/3 + liste unifiée + fiche colis + Carte + Réglages + Gmail.
    func testExpressClair() throws {
        lancer(argumentsSupplementaires: ["--force-appearance", "light"])

        // 1a. Accueil Hero Carte MapKit + fondu dégradé + bandeau (1/3)
        capture("01-accueil-hero-clair")
        verifierTitreHeroSansChevauchement()

        // 1b. Le ScrollView SwiftUI n'est pas toujours exposé comme XCUIElementTypeScrollView.
        // On vérifie d'abord le compteur du Hero, puis on effectue le même geste horizontal
        // par coordonnées normalisées que dans le parcours sombre.
        let compteur = app.descendants(matching: .any).matching(identifier: "hero-counter").firstMatch
        XCTAssertTrue(compteur.waitForExistence(timeout: 10), "Le compteur du carrousel Hero doit être accessible.")
        XCTAssertEqual(compteur.label, "1/3", "Le Hero doit commencer sur le premier colis.")

        let departHero = app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.34))
        let arriveeHero = app.coordinate(withNormalizedOffset: CGVector(dx: 0.14, dy: 0.34))
        departHero.press(forDuration: 0.05, thenDragTo: arriveeHero)

        let pageDeux = NSPredicate(format: "label == %@", "2/3")
        expectation(for: pageDeux, evaluatedWith: compteur)
        waitForExpectations(timeout: 8)
        capture("02-accueil-hero-swipe-clair")

        // Retour sur le premier colis et vérification de la pagination.
        arriveeHero.press(forDuration: 0.05, thenDragTo: departHero)
        let pageUne = NSPredicate(format: "label == %@", "1/3")
        expectation(for: pageUne, evaluatedWith: compteur)
        waitForExpectations(timeout: 8)

        // 1c. Défilement mesuré : garder les cartes visibles dans la capture,
        // sans tomber dans l'espace technique réservé au test de rétraction.
        let debutListe = app.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.86))
        let finListe = app.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.56))
        debutListe.press(forDuration: 0.05, thenDragTo: finListe)
        usleep(500_000)
        capture("03-accueil-liste-clair")

        // Remonter en haut et ouvrir la fiche colis via le bouton pilule « Ouvrir »
        app.swipeDown()
        app.swipeDown()
        app.swipeDown()
        usleep(500_000)
        let btnOuvrir = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ouvrir '")).firstMatch
        if btnOuvrir.waitForExistence(timeout: 5) {
            btnOuvrir.tap()
            sleep(2)
            capture("04-fiche-colis-clair")
            app.swipeUp()
            usleep(500_000)
            capture("04b-fiche-colis-pod-clair")
            let retour = app.navigationBars.buttons.element(boundBy: 0)
            if retour.exists { retour.tap() } else { app.swipeRight() }
            usleep(500_000)
        }

        // 1d. Onglet Carte
        onglet("Carte")
        sleep(2)
        capture("05-carte-clair")

        // 1e. Onglet Réglages + Boîte Gmail
        onglet("Réglages")
        sleep(1)
        capture("06-reglages-clair")
        let btnGmail = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Boîte Gmail'")).firstMatch
        if btnGmail.waitForExistence(timeout: 4) {
            btnGmail.tap()
            sleep(1)
            capture("07-gmail-clair")
        }
    }

    /// 2. Parcours express Mode Sombre : Hero Map Sombre + swipe 2/3 + Fiche colis Sombre + Carte Sombre.
    func testExpressSombre() throws {
        lancer(argumentsSupplementaires: ["--force-appearance", "dark"])

        // 2a. Accueil Hero Carte Sombre (1/3)
        capture("08-accueil-hero-sombre")
        verifierTitreHeroSansChevauchement()

        // 2b. Le même contrat de pagination est vérifié en mode sombre.
        let compteur = app.descendants(matching: .any).matching(identifier: "hero-counter").firstMatch
        XCTAssertTrue(compteur.waitForExistence(timeout: 10), "Le compteur du Hero doit être accessible en mode sombre.")
        XCTAssertEqual(compteur.label, "1/3", "Le Hero sombre doit commencer sur le premier colis.")

        let depart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.34))
        let arrivee = app.coordinate(withNormalizedOffset: CGVector(dx: 0.14, dy: 0.34))
        depart.press(forDuration: 0.05, thenDragTo: arrivee)
        let pageDeux = NSPredicate(format: "label == %@", "2/3")
        expectation(for: pageDeux, evaluatedWith: compteur)
        waitForExpectations(timeout: 8)
        capture("09-accueil-hero-swipe-sombre")

        // Retour sur le premier colis et ouvrir la fiche Sombre.
        arrivee.press(forDuration: 0.05, thenDragTo: depart)
        let pageUne = NSPredicate(format: "label == %@", "1/3")
        expectation(for: pageUne, evaluatedWith: compteur)
        waitForExpectations(timeout: 8)
        let btnOuvrir = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ouvrir '")).firstMatch
        if btnOuvrir.waitForExistence(timeout: 5) {
            btnOuvrir.tap()
            sleep(2)
            capture("10-fiche-colis-sombre")
            let retour = app.navigationBars.buttons.element(boundBy: 0)
            if retour.exists { retour.tap() } else { app.swipeRight() }
            usleep(500_000)
        }

        // 2c. Onglet Carte Sombre
        onglet("Carte")
        sleep(2)
        capture("11-carte-sombre")
        onglet("Réglages")
        capture("12-reglages-sombre")
    }

    /// Vérifie que le bandeau se rétracte au scroll, revient en haut et laisse les réglages accessibles.
    func testEnteteAccueilSeMasqueAuDefilementEtInterrupteursLisibles() throws {
        lancer(argumentsSupplementaires: ["--force-appearance", "dark"])

        let titreAccueil = app.staticTexts["home-header-title"]
        XCTAssertTrue(titreAccueil.waitForExistence(timeout: 8))
        // Le centre de l'écran tombe sur la carte Hero/MapKit, qui peut capter
        // le geste vertical. Démarrer dans la zone basse du contenu défilant.
        let departDefilement = app.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.88))
        let arriveeDefilement = app.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.24))
        departDefilement.press(forDuration: 0.05, thenDragTo: arriveeDefilement)
        departDefilement.press(forDuration: 0.05, thenDragTo: arriveeDefilement)
        let titreNonInteractif = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == false"),
            object: titreAccueil
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [titreNonInteractif], timeout: 5),
            .completed,
            "Le titre Accueil ne doit plus être accessible/interactif après le défilement."
        )
        // Le bas de course contient un espace technique de test ; on ne le photographie pas.
        // On vérifie d'abord le masquage, puis on capture l'interface après retour au sommet.
        app.swipeDown()
        app.swipeDown()
        XCTAssertTrue(titreAccueil.waitForExistence(timeout: 8), "Le bandeau doit réapparaître en revenant en haut.")
        XCTAssertTrue(titreAccueil.isHittable, "Le bandeau doit redevenir interactif en haut de l'accueil.")
        XCTAssertGreaterThan(titreAccueil.frame.minY, 60, "Le titre Accueil doit rester sous la zone supérieure/Dynamic Island, sans être rogné.")
        let heroSousEstimation = app.descendants(matching: .any).matching(identifier: "hero-card-0").firstMatch
        XCTAssertTrue(heroSousEstimation.waitForExistence(timeout: 8), "La carte Hero doit être présente après retour en haut.")
        XCTAssertLessThan(heroSousEstimation.frame.minY, titreAccueil.frame.maxY, "La carte doit commencer derrière l’en-tête flottant et occuper le haut de l’écran ; le bandeau reste superposé à la carte.")
        capture("13-entete-accueil-retour-haut-sombre")

        // La Tab Bar ne doit pas rester minimisée après le retour en haut.
        // On vérifie le vrai bouton accessible, puis on l'active sans coordonnées de secours.
        let boutonReglages = app.tabBars.buttons["Réglages"]
        XCTAssertTrue(
            boutonReglages.waitForExistence(timeout: 8),
            "La barre d’onglets doit rester déployée après le retour au sommet."
        )
        XCTAssertTrue(
            boutonReglages.isHittable,
            "L’onglet Réglages doit rester visible et utilisable après le défilement."
        )
        boutonReglages.tap()
        XCTAssertTrue(
            app.staticTexts["Apparence"].waitForExistence(timeout: 8),
            "L'onglet Réglages doit rester accessible après le retour au sommet."
        )
        // Les interrupteurs sont recherchés par leur libellé VoiceOver, pas par un identifiant SwiftUI non exposé comme label de switch.
        let liveToggle = app.switches.matching(NSPredicate(format: "label CONTAINS[c] %@", "Live Activity auto le jour de livraison")).firstMatch
        let statusToggle = app.switches.matching(NSPredicate(format: "label CONTAINS[c] %@", "Alertes de changement de statut")).firstMatch
        let pinToggle = app.switches.matching(NSPredicate(format: "label CONTAINS[c] %@", "Masquer le PIN sur l’écran verrouillé")).firstMatch
        XCTAssertTrue(liveToggle.waitForExistence(timeout: 8), "Le réglage Live Activity doit être accessible par VoiceOver.")
        XCTAssertTrue(liveToggle.isHittable, "Le réglage Live Activity doit être visible et utilisable.")
        for toggle in [statusToggle, pinToggle] {
            for _ in 0..<6 {
                if toggle.exists && toggle.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(toggle.exists && toggle.isHittable, "Chaque interrupteur doit être visible et accessible.")
        }
        capture("14-reglages-interrupteurs-sombre")
    }

    /// Vérifie l’intégration du panneau Hero et le viewport des cartes avec une grande taille de texte.
    func testHeroEstimationIntegreeEtCartesNonCoupeesEnGrandePolice() throws {
        lancer(argumentsSupplementaires: [
            "--force-appearance", "light",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"
        ])

        let heroViewport = app.descendants(matching: .any).matching(identifier: "hero-carousel").firstMatch
        let panneauColis = app.buttons["hero-parcel-title"]
        let panneauCompact = app.descendants(matching: .any).matching(identifier: "hero-compact-panel").firstMatch
        let prediction = app.descendants(matching: .any).matching(identifier: "hero-prediction-inline").firstMatch
        let progression = app.descendants(matching: .any).matching(identifier: "hero-progress-rail").firstMatch
        let actualiser = app.buttons["hero-prediction-refresh"]
        let titreListe = app.staticTexts["home-parcel-section-title"]
        let banniereDemo = app.descendants(matching: .any).matching(identifier: "home-demo-banner").firstMatch
        XCTAssertTrue(heroViewport.waitForExistence(timeout: 10), "Le viewport du Hero doit apparaître.")
        XCTAssertTrue(panneauColis.waitForExistence(timeout: 10), "Le panneau du colis doit être visible dans le Hero.")
        XCTAssertTrue(panneauCompact.waitForExistence(timeout: 10), "Le panneau complet doit être exposé à l’accessibilité.")
        XCTAssertTrue(prediction.waitForExistence(timeout: 10), "L’estimation compacte doit être présente avec la grande taille de texte.")
        XCTAssertTrue(progression.waitForExistence(timeout: 10), "Le rail de progression compact doit rester accessible avec la grande taille de texte.")
        XCTAssertTrue(actualiser.waitForExistence(timeout: 10), "L’action d’actualisation doit rester accessible avec la grande taille de texte.")
        XCTAssertTrue(panneauColis.label.contains(","), "Le nom et les métadonnées doivent rester accessibles dans l’étiquette du bouton.")
        XCTAssertTrue(titreListe.waitForExistence(timeout: 10), "Le titre de la liste unifiée doit être présent sous le Hero.")
        XCTAssertTrue(banniereDemo.waitForExistence(timeout: 10), "Le cadre complet de la bannière fixture doit être pris en compte.")
        let fenetre = app.windows.firstMatch.frame
        let basHero = heroViewport.frame.maxY - fenetre.minY
        XCTAssertGreaterThanOrEqual(basHero, fenetre.height * 0.60, "Le Hero doit rester immersif, proche des deux tiers de l’écran.")
        XCTAssertLessThanOrEqual(basHero, fenetre.height * 0.70, "Le Hero ne doit pas repousser la liste au-delà de la zone de référence.")
        XCTAssertGreaterThanOrEqual(banniereDemo.frame.minY, heroViewport.frame.maxY - 1, "La bannière fixture doit commencer sous la fin du Hero.")
        XCTAssertLessThanOrEqual(banniereDemo.frame.minY, heroViewport.frame.maxY + 40, "La bannière fixture ne doit pas créer un grand espace sous le Hero.")
        let margeApresBanniere = titreListe.frame.minY - banniereDemo.frame.maxY
        XCTAssertGreaterThanOrEqual(margeApresBanniere, 2, "Le titre doit suivre le cadre complet de la bannière avec une petite marge positive.")
        XCTAssertLessThanOrEqual(margeApresBanniere, 32, "Le titre ne doit pas se détacher visuellement de la bannière.")
        verifierTitreHeroSansChevauchement(maxHauteurPanneau: 320)
        XCTAssertGreaterThan(panneauColis.frame.height, 0, "Le bouton nom/métadonnées doit avoir un cadre valide.")
        XCTAssertLessThanOrEqual(panneauCompact.frame.height, 320, "Le panneau doit rester compact même en grande taille de texte.")
        XCTAssertLessThanOrEqual(panneauCompact.frame.maxY, heroViewport.frame.maxY + 1, "Le panneau du colis ne doit pas sortir du viewport Hero.")
        XCTAssertLessThanOrEqual(progression.frame.maxY, panneauCompact.frame.maxY + 1, "Le rail compact doit rester dans le panneau avec la grande taille de texte.")
        XCTAssertTrue(actualiser.isHittable, "L’action d’actualisation doit rester utilisable avec la grande taille de texte.")
        XCTAssertLessThanOrEqual(actualiser.frame.maxY, panneauCompact.frame.maxY + 1, "L’action d’actualisation doit rester dans le panneau du Hero.")

        let boutonOuvrir = app.buttons["hero-open-parcel"]
        XCTAssertTrue(boutonOuvrir.waitForExistence(timeout: 10), "Le CTA Ouvrir doit apparaître dans le Hero.")
        XCTAssertTrue(boutonOuvrir.isHittable, "Le CTA Ouvrir doit rester utilisable avec la grande taille de texte.")
        XCTAssertFalse(panneauColis.frame.intersects(boutonOuvrir.frame), "Le bouton de nom ne doit pas recouvrir l’action principale.")
        XCTAssertGreaterThanOrEqual(boutonOuvrir.frame.minX, heroViewport.frame.minX - 1, "Le CTA ne doit pas dépasser le bord gauche du Hero.")
        XCTAssertLessThanOrEqual(boutonOuvrir.frame.maxX, heroViewport.frame.maxX + 1, "Le CTA ne doit pas dépasser le bord droit du Hero.")
        XCTAssertGreaterThanOrEqual(boutonOuvrir.frame.minY, heroViewport.frame.minY - 1, "Le CTA ne doit pas dépasser le haut du Hero.")
        XCTAssertLessThanOrEqual(boutonOuvrir.frame.maxY, heroViewport.frame.maxY + 1, "Le CTA doit rester entièrement dans le Hero.")

        let carrousel = app.descendants(matching: .any).matching(identifier: "home-parcel-carousel").firstMatch
        let premiereCarte = app.buttons["home-parcel-card-0"]
        for _ in 0..<5 where !carrousel.isHittable || !premiereCarte.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(carrousel.waitForExistence(timeout: 8), "Le carrousel doit rester accessible sous le Hero.")
        XCTAssertTrue(premiereCarte.waitForExistence(timeout: 8), "La première carte doit être accessible.")
        XCTAssertGreaterThan(premiereCarte.frame.height, 160, "La carte ne doit pas être réduite à une bande coupée.")
        XCTAssertGreaterThanOrEqual(premiereCarte.frame.minY, carrousel.frame.minY - 1)
        XCTAssertLessThanOrEqual(premiereCarte.frame.maxY, carrousel.frame.maxY + 1, "La carte doit rester entièrement dans le viewport vertical.")
        for index in [0, 1] {
            let carteVisible = app.buttons["home-parcel-card-\(index)"]
            if carteVisible.exists {
                XCTAssertGreaterThanOrEqual(carteVisible.frame.minX, carrousel.frame.minX - 1, "Une carte ne doit pas dépasser le bord gauche du viewport horizontal.")
                XCTAssertLessThanOrEqual(carteVisible.frame.maxX, carrousel.frame.maxX + 1, "Une carte ne doit pas dépasser le bord droit du viewport horizontal.")
            }
        }

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 8), "La tab bar doit rester visible pendant le défilement.")
        for _ in 0..<3 {
            let debutHorizontal = carrousel.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.50))
            let finHorizontal = carrousel.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.50))
            debutHorizontal.press(forDuration: 0.05, thenDragTo: finHorizontal)
        }
        let derniereCarte = app.buttons["home-parcel-card-2"]
        XCTAssertTrue(derniereCarte.waitForExistence(timeout: 8), "La dernière carte fixture doit rester accessible dans le carrousel.")
        for _ in 0..<5 where derniereCarte.frame.maxY > tabBar.frame.minY - 8 {
            let debutVertical = app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.86))
            let finVertical = app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.38))
            debutVertical.press(forDuration: 0.05, thenDragTo: finVertical)
        }
        XCTAssertTrue(derniereCarte.isHittable, "La dernière carte doit pouvoir être entièrement ramenée dans le viewport après défilement horizontal.")
        XCTAssertGreaterThanOrEqual(derniereCarte.frame.minY, carrousel.frame.minY - 1, "La dernière carte ne doit pas être coupée en haut du carrousel.")
        XCTAssertLessThanOrEqual(derniereCarte.frame.maxY, carrousel.frame.maxY + 1, "La dernière carte doit être entièrement dans le viewport du carrousel.")
        XCTAssertLessThanOrEqual(derniereCarte.frame.maxY, tabBar.frame.minY - 8, "La dernière carte doit finir au moins 8 pt au-dessus de la tab bar.")
        XCTAssertFalse(derniereCarte.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Le contenu utile de la dernière carte doit rester accessible par VoiceOver.")

        derniereCarte.tap()
        let autresInformations = app.buttons["Autres informations"]
        XCTAssertTrue(autresInformations.waitForExistence(timeout: 8), "La fiche du dernier colis doit rester accessible depuis sa carte.")
        autresInformations.tap()
        XCTAssertTrue(app.staticTexts["NUMÉRO DE SUIVI"].waitForExistence(timeout: 8), "Les détails et actions complètes doivent rester accessibles dans la fiche développée.")
    }

    /// Capture la vraie Dynamic Island du SpringBoard avec une Live Activity ActivityKit active.
    func testDynamicIslandLiveActivity() throws {
        lancer(argumentsSupplementaires: ["--force-appearance", "dark", "--screenshot-live-activity"])

        let demarrer = app.buttons["start-live-activity-capture"]
        XCTAssertTrue(demarrer.waitForExistence(timeout: 10), "Le bouton de test Dynamic Island doit être présent.")
        demarrer.tap()

        let confirmation = app.descendants(matching: .any)["kargo-status-banner"]
        XCTAssertTrue(
            confirmation.waitForExistence(timeout: 25),
            "Le chemin de capture doit retourner un résultat ActivityKit accessible."
        )
        XCTAssertTrue(
            confirmation.label.localizedCaseInsensitiveContains("épinglé"),
            "ActivityKit n'a pas créé l'activité : \(confirmation.label)"
        )

        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sleep(6)
        capture("15-dynamic-island-compact", dynamicIslandDeveloppee: false)

        // Appui long au centre de la zone capteurs : iOS développe la Live Activity.
        let zoneDynamicIsland = springboard.coordinate(
            withNormalizedOffset: CGVector(dx: 0.50, dy: 0.025)
        )
        zoneDynamicIsland.press(forDuration: 1.2)
        sleep(4)
        capture("16-dynamic-island-developpee", dynamicIslandDeveloppee: true)

        app.activate()
    }

    /// Vérifie que la navigation principale reste accessible après la refonte.
    func testNavigationPrincipaleEtAccesAjout() throws {
        lancer()

        let tabs = app.tabBars.buttons
        XCTAssertTrue(tabs["Colis"].exists, "L’onglet Colis doit être présent.")
        XCTAssertTrue(tabs["Carte"].exists, "L’onglet Carte doit être présent.")
        XCTAssertTrue(tabs["Archives"].exists, "L’onglet Archives doit être présent.")
        XCTAssertTrue(tabs["Réglages"].exists, "L’onglet Réglages doit être présent.")

        tabs["Carte"].tap()
        XCTAssertTrue(app.maps.firstMatch.waitForExistence(timeout: 8) || app.otherElements.firstMatch.exists)
        let mapFilter = app.descendants(matching: .any).matching(identifier: "map-parcel-filter").firstMatch
        XCTAssertFalse(mapFilter.exists, "Les filtres Tous / À retirer / En transit ne doivent plus apparaître.")
        XCTAssertFalse(app.buttons["Colis précédent sur la carte"].exists, "La flèche de navigation précédente doit être supprimée.")
        XCTAssertFalse(app.buttons["Colis suivant sur la carte"].exists, "La flèche de navigation suivante doit être supprimée.")

        tabs["Archives"].tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5))

        tabs["Réglages"].tap()
        XCTAssertTrue(app.staticTexts["Apparence"].waitForExistence(timeout: 5))

        tabs["Colis"].tap()
        XCTAssertTrue(app.buttons["Ajouter un colis"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Rechercher"].exists)
    }

}
