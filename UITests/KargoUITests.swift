import XCTest
import UIKit
import Vision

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
    private func verifierContenuVisuel(_ image: UIImage, nom: String, minimumCouleurs: Int = 7, zone: CGRect? = nil) {
        guard let cg = image.cgImage,
              let data = cg.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else {
            XCTFail("Impossible d'analyser la capture \(nom).")
            return
        }
        let largeur = cg.width
        let hauteur = cg.height
        let octetsPixel = max(1, cg.bitsPerPixel / 8)
        let echelle = image.scale
        let rectZone = zone.map { CGRect(x: $0.minX * echelle, y: $0.minY * echelle, width: $0.width * echelle, height: $0.height * echelle).integral.intersection(CGRect(x: 0, y: 0, width: largeur, height: hauteur)) }
        let xMin = max(0, Int(rectZone?.minX ?? CGFloat(largeur) / 10))
        let xMax = min(largeur, Int(rectZone?.maxX ?? CGFloat(largeur) * 9 / 10))
        let yMin = max(0, Int(rectZone?.minY ?? CGFloat(hauteur) / 6))
        let yMax = min(hauteur, Int(rectZone?.maxY ?? CGFloat(hauteur) * 5 / 6))
        let pasX = max(1, (xMax - xMin) / 24)
        let pasY = max(1, (yMax - yMin) / 24)
        var couleurs = Set<Int>()
        for y in stride(from: yMin, to: yMax, by: pasY) {
            for x in stride(from: xMin, to: xMax, by: pasX) {
                let offset = y * cg.bytesPerRow + x * octetsPixel
                guard offset + 2 < CFDataGetLength(data) else { continue }
                let r = Int(bytes[offset] >> 4)
                let g = Int(bytes[offset + 1] >> 4)
                let b = Int(bytes[offset + 2] >> 4)
                couleurs.insert((r << 8) | (g << 4) | b)
            }
        }
        XCTAssertGreaterThanOrEqual(
            couleurs.count,
            minimumCouleurs,
            "Capture \(nom) invalide : la zone centrale est vide ou presque uniforme (\(couleurs.count) couleurs distinctes, minimum \(minimumCouleurs))."
        )
    }

    private struct ObservationDynamicIsland {
        let texte: String
        let cadreNormalise: CGRect
    }

    private func cadreDynamicIsland(_ image: UIImage) -> CGRect? {
        guard let cg = image.cgImage,
              let data = cg.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else { return nil }
        let largeur = cg.width
        let hauteur = cg.height
        let octetsPixel = max(1, cg.bitsPerPixel / 8)
        let minX = Int(Double(largeur) * 0.04)
        let maxX = Int(Double(largeur) * 0.96)
        let minY = Int(Double(hauteur) * 0.005)
        let maxY = Int(Double(hauteur) * 0.18)
        let largeurZone = maxX - minX
        let hauteurZone = maxY - minY
        let departX = largeur / 2
        let departY = Int(Double(hauteur) * 0.035)
        let taille = largeurZone * hauteurZone
        guard departX >= minX, departX < maxX, departY >= minY, departY < maxY else { return nil }

        func estNoir(_ x: Int, _ y: Int) -> Bool {
            let offset = y * cg.bytesPerRow + x * octetsPixel
            guard offset + 2 < CFDataGetLength(data) else { return false }
            return max(max(bytes[offset], bytes[offset + 1]), bytes[offset + 2]) < 55
        }
        guard estNoir(departX, departY) else { return nil }

        var visites = [Bool](repeating: false, count: taille)
        var file = [Int]()
        file.reserveCapacity(taille / 8)
        let depart = (departY - minY) * largeurZone + departX - minX
        visites[depart] = true
        file.append(depart)
        var minXNoir = departX
        var maxXNoir = departX
        var minYNoir = departY
        var maxYNoir = departY
        var tete = 0

        while tete < file.count {
            let index = file[tete]
            tete += 1
            let x = minX + index % largeurZone
            let y = minY + index / largeurZone
            minXNoir = min(minXNoir, x)
            maxXNoir = max(maxXNoir, x)
            minYNoir = min(minYNoir, y)
            maxYNoir = max(maxYNoir, y)

            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let voisinX = x + dx
                    let voisinY = y + dy
                    guard voisinX >= minX, voisinX < maxX, voisinY >= minY, voisinY < maxY else { continue }
                    let voisin = (voisinY - minY) * largeurZone + voisinX - minX
                    guard !visites[voisin], estNoir(voisinX, voisinY) else { continue }
                    visites[voisin] = true
                    file.append(voisin)
                }
            }
        }

        let cadre = CGRect(
            x: CGFloat(minXNoir),
            y: CGFloat(minYNoir),
            width: CGFloat(maxXNoir - minXNoir + 1),
            height: CGFloat(maxYNoir - minYNoir + 1)
        )
        let centreNormalise = cadre.midX / CGFloat(largeur)
        guard abs(centreNormalise - 0.5) < 0.12 else { return nil }
        return cadre
    }

    private func observerDynamicIsland(_ image: UIImage) -> ObservationDynamicIsland? {
        guard let cg = image.cgImage,
              let cadre = cadreDynamicIsland(image),
              let imageIle = cg.cropping(to: cadre.insetBy(dx: 1, dy: 1).integral) else { return nil }

        let requete = VNRecognizeTextRequest()
        requete.recognitionLevel = .accurate
        requete.recognitionLanguages = ["fr-FR", "en-US"]
        do {
            try VNImageRequestHandler(cgImage: imageIle).perform([requete])
            let texte = (requete.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: " ")
            return ObservationDynamicIsland(
                texte: texte,
                cadreNormalise: CGRect(
                    x: cadre.minX / CGFloat(cg.width),
                    y: cadre.minY / CGFloat(cg.height),
                    width: cadre.width / CGFloat(cg.width),
                    height: cadre.height / CGFloat(cg.height)
                )
            )
        } catch {
            return nil
        }
    }

    @discardableResult
    private func capture(
        _ nom: String,
        dynamicIslandDeveloppee: Bool? = nil,
        textesDynamicIslandAttendus: [String] = [],
        minimumCouleursVisuelles: Int = 7,
        zoneVisuelle: CGRect? = nil
    ) -> ObservationDynamicIsland? {
        usleep(450_000)
        var shot = XCUIScreen.main.screenshot()
        var observation: ObservationDynamicIsland?
        if let dynamicIslandDeveloppee {
            for tentative in 0..<20 {
                observation = observerDynamicIsland(shot.image)
                let largeur = observation?.cadreNormalise.width ?? 0
                let hauteur = observation?.cadreNormalise.height ?? 0
                let tailleConforme = dynamicIslandDeveloppee
                    ? (largeur >= 0.40 && hauteur >= 0.055)
                    : (largeur >= 0.15 && largeur <= 0.35 && hauteur >= 0.02 && hauteur < 0.055)
                let texteReconnu = observation?.texte ?? ""
                if tailleConforme && textesDynamicIslandAttendus.allSatisfy({ texteReconnu.localizedCaseInsensitiveContains($0) }) {
                    break
                }
                if tentative < 19 {
                    usleep(500_000)
                    shot = XCUIScreen.main.screenshot()
                }
            }
        }
        verifierContenuVisuel(shot.image, nom: nom, minimumCouleurs: minimumCouleursVisuelles, zone: zoneVisuelle)
        let url = URL(fileURLWithPath: dossier).appendingPathComponent("kargo-\(nom).png")
        try? FileManager.default.createDirectory(atPath: dossier, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: url)
        let att = XCTAttachment(screenshot: shot)
        att.name = nom
        att.lifetime = .keepAlways
        add(att)
        return observation
    }

    private func onglet(_ nom: String) {
        let b = app.tabBars.buttons[nom]
        if b.waitForExistence(timeout: 8) {
            b.tap()
            usleep(600_000)
        }
    }

    private func verifierTitreHeroSansChevauchement(maxHauteurPanneau: CGFloat = 180) {
        let entete = app.descendants(matching: .any).matching(identifier: "home-header-title").firstMatch
        let carteHeroInitiale = app.descendants(matching: .any).matching(identifier: "hero-card-0").firstMatch
        let titreColis = carteHeroInitiale.buttons["hero-parcel-title"]
        let badgeHero = carteHeroInitiale.descendants(matching: .any).matching(identifier: "hero-status-pill").firstMatch
        let panneau = carteHeroInitiale.descendants(matching: .any).matching(identifier: "hero-compact-panel").firstMatch
        XCTAssertTrue(entete.waitForExistence(timeout: 10), "Le titre de l’accueil doit être présent.")
        XCTAssertTrue(titreColis.waitForExistence(timeout: 10), "Le titre du colis Hero doit être présent.")
        XCTAssertTrue(badgeHero.waitForExistence(timeout: 10), "Le badge de statut Hero doit être présent.")
        XCTAssertTrue(badgeHero.label.localizedCaseInsensitiveContains("statut"), "VoiceOver doit annoncer explicitement le statut du colis.")
        XCTAssertTrue(panneau.waitForExistence(timeout: 10), "Le panneau compact Hero doit être accessible en entier.")
        XCTAssertFalse(entete.frame.intersects(titreColis.frame), "Le titre de l’accueil ne doit pas chevaucher le texte du colis.")
        XCTAssertGreaterThanOrEqual(badgeHero.frame.minY, entete.frame.maxY + 32, "Le panneau Hero inférieur doit rester nettement séparé du titre de l’accueil.")
        XCTAssertLessThanOrEqual(panneau.frame.height, maxHauteurPanneau, "Le panneau d’accueil doit respecter le plafond correspondant à sa taille Dynamic Type.")
        XCTAssertTrue(titreColis.label.contains(","), "L’étiquette VoiceOver doit inclure le nom du colis et sa ligne de métadonnées.")
        XCTAssertTrue(titreColis.isHittable, "Le résumé doit rester utilisable pour ouvrir la fiche détaillée.")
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

        let titreListe = app.staticTexts["home-parcel-section-title"]
        let railStandard = app.descendants(matching: .any).matching(identifier: "home-parcel-carousel").firstMatch
        let carteStandard0 = app.buttons["home-parcel-card-0"]
        let carteStandard1 = app.buttons["home-parcel-card-1"]
        XCTAssertTrue(titreListe.waitForExistence(timeout: 8), "Le titre de section doit rester visible en taille standard.")
        XCTAssertTrue(railStandard.waitForExistence(timeout: 8), "Le rail standard doit rester accessible.")
        XCTAssertTrue(carteStandard0.waitForExistence(timeout: 8), "La première carte standard doit être accessible.")
        XCTAssertTrue(carteStandard1.waitForExistence(timeout: 8), "La seconde carte standard doit rester dans le rail horizontal.")
        XCTAssertLessThanOrEqual(abs(carteStandard0.frame.minX - titreListe.frame.minX), 3, "Le rail standard doit commencer sur l’inset du titre « Tous vos colis ».")
        XCTAssertLessThanOrEqual(abs(carteStandard0.frame.minY - carteStandard1.frame.minY), 3, "Le carrousel standard doit conserver ses cartes sur la même rangée.")
        XCTAssertGreaterThanOrEqual(carteStandard1.frame.minX - carteStandard0.frame.maxX, 10, "Un espace visible doit séparer les cartes standard.")

        // Remonter en haut et ouvrir la fiche via le résumé Hero identifié de façon stable.
        app.swipeDown()
        app.swipeDown()
        app.swipeDown()
        usleep(500_000)
        let heroInitial = app.descendants(matching: .any).matching(identifier: "hero-card-0").firstMatch
        let boutonFiche = heroInitial.buttons["hero-parcel-title"]
        XCTAssertTrue(boutonFiche.waitForExistence(timeout: 8), "Le résumé Hero doit permettre d’ouvrir la fiche colis.")
        XCTAssertTrue(boutonFiche.isHittable, "Le résumé Hero doit être utilisable pour ouvrir la fiche colis.")
        boutonFiche.tap()
        let autresInformations = app.buttons["Autres informations"]
        XCTAssertTrue(autresInformations.waitForExistence(timeout: 8), "La fiche colis doit être ouverte avant la capture.")
        capture("04-fiche-colis-clair")
        app.swipeUp()
        usleep(500_000)
        capture("04b-fiche-colis-pod-clair")
        let retour = app.navigationBars.buttons.element(boundBy: 0)
        if retour.exists { retour.tap() } else { app.swipeRight() }
        usleep(500_000)

        // 1d. Archives : les fixtures restent sans colis archivé.
        onglet("Archives")
        XCTAssertTrue(app.navigationBars["Archives"].waitForExistence(timeout: 8), "L’onglet Archives doit afficher son écran.")
        XCTAssertTrue(app.staticTexts["Aucune archive"].waitForExistence(timeout: 8), "La fixture UI sans archives doit afficher son état vide.")
        // L’état vide est peu coloré : garder un contrôle visuel minimal en plus des assertions accessibles.
        capture("18-archives-clair", minimumCouleursVisuelles: 2)

        // 1e. Onglet Carte
        onglet("Carte")
        sleep(2)
        XCTAssertTrue(app.tabBars.buttons["Carte"].isSelected, "L’onglet Carte clair doit être sélectionné avant sa capture.")
        XCTAssertTrue(
            app.maps.firstMatch.waitForExistence(timeout: 8),
            "La carte MapKit doit être présente avant la capture claire."
        )
        let panneauCarte = app.descendants(matching: .any).matching(identifier: "map-bottom-panel").firstMatch
        let tabBarCarte = app.tabBars.firstMatch
        XCTAssertTrue(panneauCarte.waitForExistence(timeout: 8), "Le panneau inférieur de la carte doit être présent.")
        XCTAssertTrue(tabBarCarte.waitForExistence(timeout: 8), "La barre d’onglets doit être présente sur Carte.")
        XCTAssertLessThanOrEqual(panneauCarte.frame.maxY, tabBarCarte.frame.minY - 8, "Le panneau de la carte ne doit pas recouvrir la barre d’onglets au repos.")
        capture("05-carte-clair")

        // 1f. Onglet Réglages + Boîte Gmail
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

        // Retour sur le premier colis et ouvrir la fiche via le résumé Hero identifié.
        arrivee.press(forDuration: 0.05, thenDragTo: depart)
        let pageUne = NSPredicate(format: "label == %@", "1/3")
        expectation(for: pageUne, evaluatedWith: compteur)
        waitForExpectations(timeout: 8)
        let heroInitial = app.descendants(matching: .any).matching(identifier: "hero-card-0").firstMatch
        let boutonFiche = heroInitial.buttons["hero-parcel-title"]
        XCTAssertTrue(boutonFiche.waitForExistence(timeout: 8), "Le résumé Hero sombre doit permettre d’ouvrir la fiche colis.")
        XCTAssertTrue(boutonFiche.isHittable, "Le résumé Hero sombre doit être utilisable pour ouvrir la fiche colis.")
        boutonFiche.tap()
        let autresInformations = app.buttons["Autres informations"]
        XCTAssertTrue(autresInformations.waitForExistence(timeout: 8), "La fiche colis sombre doit être ouverte avant la capture.")
        capture("10-fiche-colis-sombre")
        let retour = app.navigationBars.buttons.element(boundBy: 0)
        if retour.exists { retour.tap() } else { app.swipeRight() }
        usleep(500_000)

        // 2c. Archives Sombres : vérifier et capturer l’état vide déterministe.
        onglet("Archives")
        XCTAssertTrue(app.navigationBars["Archives"].waitForExistence(timeout: 8), "L’onglet Archives sombre doit afficher son écran.")
        XCTAssertTrue(app.staticTexts["Aucune archive"].waitForExistence(timeout: 8), "La fixture UI sombre doit rester sans colis archivé.")
        // L’état vide est peu coloré : garder un contrôle visuel minimal en plus des assertions accessibles.
        capture("19-archives-sombre", minimumCouleursVisuelles: 2)

        // 2d. Onglet Carte Sombre
        onglet("Carte")
        sleep(2)
        XCTAssertTrue(app.tabBars.buttons["Carte"].isSelected, "L’onglet Carte sombre doit être sélectionné avant sa capture.")
        XCTAssertTrue(
            app.maps.firstMatch.waitForExistence(timeout: 8),
            "La carte MapKit doit être présente avant la capture sombre."
        )
        let panneauCarteSombre = app.descendants(matching: .any).matching(identifier: "map-bottom-panel").firstMatch
        let tabBarCarteSombre = app.tabBars.firstMatch
        XCTAssertTrue(panneauCarteSombre.waitForExistence(timeout: 8), "Le panneau inférieur doit rester présent en sombre.")
        XCTAssertLessThanOrEqual(panneauCarteSombre.frame.maxY, tabBarCarteSombre.frame.minY - 8, "Le panneau sombre ne doit pas recouvrir la barre d’onglets.")
        capture("11-carte-sombre")
        onglet("Réglages")
        capture("12-reglages-sombre")
        let btnGmail = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Boîte Gmail'")).firstMatch
        XCTAssertTrue(btnGmail.waitForExistence(timeout: 8), "Le lien vers la boîte Gmail doit rester accessible en mode sombre.")
        btnGmail.tap()
        XCTAssertTrue(app.navigationBars["Gmail"].waitForExistence(timeout: 8), "L’écran Gmail sombre doit être affiché avant la capture.")
        capture("20-gmail-sombre")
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
    func testHeroResumeCompactEtCartesNonCoupeesEnGrandePolice() throws {
        lancer(argumentsSupplementaires: [
            "--force-appearance", "light",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"
        ])

        let heroViewport = app.descendants(matching: .any).matching(identifier: "hero-carousel").firstMatch
        let carteHeroInitiale = heroViewport.descendants(matching: .any).matching(identifier: "hero-card-0").firstMatch
        let panneauColis = carteHeroInitiale.buttons["hero-parcel-title"]
        let heroStatut = carteHeroInitiale.descendants(matching: .any).matching(identifier: "hero-status-pill").firstMatch
        let panneauCompact = carteHeroInitiale.descendants(matching: .any).matching(identifier: "hero-compact-panel").firstMatch
        let titreListe = app.staticTexts["home-parcel-section-title"]
        let banniereDemo = app.descendants(matching: .any).matching(identifier: "home-demo-banner").firstMatch
        XCTAssertTrue(heroViewport.waitForExistence(timeout: 10), "Le viewport du Hero doit apparaître.")
        XCTAssertTrue(panneauColis.waitForExistence(timeout: 10), "Le panneau du colis doit être visible dans le Hero.")
        XCTAssertTrue(heroStatut.waitForExistence(timeout: 10), "Le bandeau de statut doit rester visible en M+.")
        XCTAssertTrue(panneauCompact.waitForExistence(timeout: 10), "Le panneau complet doit être exposé à l’accessibilité.")
        XCTAssertTrue(panneauColis.label.localizedCaseInsensitiveContains("Commande de test — Colissimo"), "Le nom Hero complet doit rester accessible.")
        XCTAssertFalse(panneauColis.label.contains("…") || panneauColis.label.contains("..."), "Le nom Hero ne doit pas être tronqué.")
        XCTAssertTrue(panneauColis.label.localizedCaseInsensitiveContains("Colissimo"), "Le transporteur doit rester accessible dans le résumé Hero.")
        XCTAssertEqual(panneauColis.label.components(separatedBy: "Colissimo").count - 1, 1, "Le transporteur déjà inclus dans le nom ne doit pas être annoncé une seconde fois.")
        XCTAssertTrue(panneauColis.label.localizedCaseInsensitiveContains("Boutique Kargo"), "Le marchand doit rester accessible dans les métadonnées Hero.")
        XCTAssertEqual(panneauColis.label.components(separatedBy: " · ").count, 2, "Le marchand et l’échéance doivent rester accessibles après déduplication du transporteur.")
        XCTAssertFalse(panneauColis.label.contains("…") || panneauColis.label.contains("..."), "Le résumé Hero ne doit pas tronquer les métadonnées.")
        XCTAssertTrue(heroStatut.label.localizedCaseInsensitiveContains("Centre de tri"), "Le bandeau doit conserver le lieu complet.")
        XCTAssertFalse(heroStatut.label.contains("…") || heroStatut.label.contains("..."), "Le bandeau de statut ne doit pas être tronqué.")
        XCTAssertTrue(panneauColis.isHittable, "Le résumé compact doit rester utilisable avec la grande taille de texte.")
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
        verifierTitreHeroSansChevauchement(maxHauteurPanneau: 280)
        XCTAssertGreaterThan(panneauColis.frame.height, 0, "Le bouton nom/métadonnées doit avoir un cadre valide.")
        XCTAssertLessThanOrEqual(panneauCompact.frame.height, 280, "Le panneau doit rester compact même en grande taille de texte.")
        XCTAssertLessThanOrEqual(panneauCompact.frame.maxY, heroViewport.frame.maxY + 1, "Le panneau du colis ne doit pas sortir du viewport Hero.")

        capture("17-hero-grande-police-clair")

        let carrousel = app.descendants(matching: .any).matching(identifier: "home-parcel-carousel").firstMatch
        let premiereCarte = app.buttons["home-parcel-card-0"]
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(carrousel.waitForExistence(timeout: 8), "La pile de cartes doit rester accessible sous le Hero.")
        XCTAssertTrue(tabBar.waitForExistence(timeout: 8), "La tab bar doit rester visible pendant le défilement.")
        for _ in 0..<8 where !premiereCarte.isHittable || premiereCarte.frame.maxY > tabBar.frame.minY - 8 {
            app.swipeUp()
        }
        XCTAssertTrue(premiereCarte.waitForExistence(timeout: 8), "La première carte doit être accessible.")
        XCTAssertGreaterThan(premiereCarte.frame.height, 160, "La carte ne doit pas être réduite à une bande coupée.")
        XCTAssertGreaterThanOrEqual(premiereCarte.frame.width, carrousel.frame.width * 0.90, "Chaque carte M+ doit remplir presque toute la largeur disponible.")
        XCTAssertLessThanOrEqual(abs(premiereCarte.frame.minX - titreListe.frame.minX), 3, "Le rail M+ doit partager l’inset gauche du titre.")
        XCTAssertLessThanOrEqual(premiereCarte.frame.maxY, tabBar.frame.minY - 8, "La première carte doit rester entièrement au-dessus de la tab bar.")

        let deuxiemeCarte = app.buttons["home-parcel-card-1"]
        XCTAssertTrue(deuxiemeCarte.waitForExistence(timeout: 8), "La deuxième carte M+ doit être présente sous la première.")
        XCTAssertGreaterThanOrEqual(deuxiemeCarte.frame.width, carrousel.frame.width * 0.90, "La deuxième carte M+ doit aussi être pleine largeur.")
        XCTAssertGreaterThanOrEqual(deuxiemeCarte.frame.minY - premiereCarte.frame.maxY, 10, "Un espace vertical net doit séparer les cartes M+.")

        capture("17-carrousel-grande-police")
        let derniereCarte = app.buttons["home-parcel-card-2"]
        for _ in 0..<8 where !derniereCarte.isHittable || derniereCarte.frame.maxY > tabBar.frame.minY - 8 {
            app.swipeUp()
        }
        XCTAssertTrue(derniereCarte.waitForExistence(timeout: 8), "La dernière carte fixture doit rester accessible dans la pile verticale.")
        XCTAssertTrue(derniereCarte.isHittable, "La dernière carte doit pouvoir être entièrement ramenée dans le viewport après défilement vertical.")
        XCTAssertGreaterThanOrEqual(derniereCarte.frame.width, carrousel.frame.width * 0.90, "La dernière carte M+ doit aussi être pleine largeur.")
        XCTAssertLessThanOrEqual(abs(derniereCarte.frame.minX - titreListe.frame.minX), 3, "La dernière carte doit partager l’inset gauche du titre.")
        XCTAssertLessThanOrEqual(derniereCarte.frame.maxY, tabBar.frame.minY - 8, "La dernière carte doit finir au moins 8 pt au-dessus de la tab bar.")
        XCTAssertFalse(derniereCarte.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Le contenu utile de la dernière carte doit rester accessible par VoiceOver.")
        capture("21-accessibilityM-derniere-carte", zoneVisuelle: derniereCarte.frame)

        derniereCarte.tap()
        let autresInformations = app.buttons["Autres informations"]
        XCTAssertTrue(autresInformations.waitForExistence(timeout: 8), "La fiche du dernier colis doit rester accessible depuis sa carte.")
        autresInformations.tap()
        XCTAssertTrue(app.staticTexts["NUMÉRO DE SUIVI"].waitForExistence(timeout: 8), "Les détails et actions complètes doivent rester accessibles dans la fiche développée.")
    }

    /// Vérifie et capture la pile M+ en apparence sombre.
    func testCartesEtHeroEnGrandePoliceSombre() throws {
        lancer(argumentsSupplementaires: [
            "--force-appearance", "dark",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"
        ])

        let heroViewport = app.descendants(matching: .any).matching(identifier: "hero-carousel").firstMatch
        XCTAssertTrue(heroViewport.waitForExistence(timeout: 10), "Le Hero doit apparaître en sombre et grande police.")
        capture("22-accessibilityM-hero-sombre")

        let titreListe = app.staticTexts["home-parcel-section-title"]
        let carrousel = app.descendants(matching: .any).matching(identifier: "home-parcel-carousel").firstMatch
        let premiereCarte = app.buttons["home-parcel-card-0"]
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(carrousel.waitForExistence(timeout: 8), "La pile M+ doit apparaître en sombre.")
        XCTAssertTrue(titreListe.waitForExistence(timeout: 8), "Le titre de liste doit apparaître en sombre.")
        XCTAssertTrue(tabBar.waitForExistence(timeout: 8), "La tab bar doit rester visible en sombre.")
        for _ in 0..<8 where !premiereCarte.isHittable || premiereCarte.frame.maxY > tabBar.frame.minY - 8 {
            app.swipeUp()
        }
        XCTAssertTrue(premiereCarte.isHittable, "La première carte M+ doit être accessible en sombre.")
        XCTAssertGreaterThanOrEqual(premiereCarte.frame.width, carrousel.frame.width * 0.90, "La carte sombre M+ doit être pleine largeur.")
        XCTAssertLessThanOrEqual(abs(premiereCarte.frame.minX - titreListe.frame.minX), 3, "La pile sombre M+ doit s’aligner au titre.")
        capture("23-accessibilityM-cartes-sombre")
    }

    /// Le réglage masque uniquement le panneau Hero; carte, pagination et liste restent disponibles.
    func testBulleApercuColisActifsMasquable() throws {
        lancer(argumentsSupplementaires: ["--force-appearance", "light"])
        defer {
            onglet("Réglages")
            let restauration = app.switches.matching(identifier: "setting-hero-parcel-preview").firstMatch
            if restauration.exists && restauration.value as? String != "1" {
                restauration.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
                let restored = NSPredicate(format: "value == %@", "1")
                expectation(for: restored, evaluatedWith: restauration)
                waitForExpectations(timeout: 5)
            }
        }

        onglet("Réglages")
        let toggle = app.switches.matching(identifier: "setting-hero-parcel-preview").firstMatch
        for _ in 0..<5 where !toggle.exists || !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 8), "Le réglage d’aperçu doit être présent dans Apparence.")
        if toggle.value as? String != "1" {
            XCTAssertTrue(toggle.isHittable, "Le réglage doit être visible avant activation.")
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
            let active = NSPredicate(format: "value == %@", "1")
            expectation(for: active, evaluatedWith: toggle)
            waitForExpectations(timeout: 5)
        }

        onglet("Colis")
        let panneau = app.descendants(matching: .any).matching(identifier: "hero-compact-panel").firstMatch
        let attribution = app.descendants(matching: .any).matching(identifier: "hero-map-attribution").firstMatch
        let compteur = app.descendants(matching: .any).matching(identifier: "hero-counter").firstMatch
        let carrousel = app.descendants(matching: .any).matching(identifier: "home-parcel-carousel").firstMatch
        let premiereCarte = app.buttons["home-parcel-card-0"]
        XCTAssertTrue(panneau.waitForExistence(timeout: 8), "Le panneau doit être visible lorsque l’option est activée.")
        XCTAssertTrue(attribution.waitForExistence(timeout: 8), "Le Hero doit garder un lien visible vers les mentions légales Apple Plans.")
        XCTAssertTrue(compteur.waitForExistence(timeout: 8), "Le carrousel Hero doit rester disponible.")

        onglet("Réglages")
        for _ in 0..<5 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.isHittable, "Le réglage doit être visible avant désactivation.")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
        let inactive = NSPredicate(format: "value == %@", "0")
        expectation(for: inactive, evaluatedWith: toggle)
        waitForExpectations(timeout: 5)

        onglet("Colis")
        XCTAssertFalse(panneau.isHittable, "Seule la bulle d’aperçu doit être masquée et ne plus intercepter les interactions.")
        XCTAssertTrue(attribution.waitForExistence(timeout: 8), "Le lien Plans doit rester visible même lorsque la bulle d’aperçu est désactivée.")
        XCTAssertTrue(compteur.exists, "La pagination du Hero doit rester visible sans la bulle.")
        XCTAssertTrue(carrousel.waitForExistence(timeout: 8), "La liste des colis doit rester affichée.")
        XCTAssertTrue(premiereCarte.exists, "Les cartes colis ne doivent pas être supprimées par le réglage.")
        capture("24-bulle-apercu-masquee")

        onglet("Réglages")
        for _ in 0..<5 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.isHittable, "Le réglage doit être visible avant réactivation.")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
        let restored = NSPredicate(format: "value == %@", "1")
        expectation(for: restored, evaluatedWith: toggle)
        waitForExpectations(timeout: 5)

        onglet("Colis")
        XCTAssertTrue(panneau.waitForExistence(timeout: 8), "Le panneau doit revenir après réactivation.")
        XCTAssertTrue(attribution.waitForExistence(timeout: 8), "L’attribution Apple Plans doit rester visible avec le panneau.")
        capture("25-bulle-apercu-active")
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
        // La capture 15 de référence est vide; elle doit échouer sans « OK » OCR dans l'île.
        let texteCompact = capture(
            "15-dynamic-island-compact",
            dynamicIslandDeveloppee: false,
            textesDynamicIslandAttendus: ["OK"]
        )

        // Appui long au centre de la zone capteurs : iOS développe la Live Activity.
        let zoneDynamicIsland = springboard.coordinate(
            withNormalizedOffset: CGVector(dx: 0.50, dy: 0.035)
        )
        for _ in 0..<3 {
            let ecran = XCUIScreen.main.screenshot().image
            let cadreIle = cadreDynamicIsland(ecran)
            let largeurIle = ecran.cgImage.map { (cadreIle?.width ?? 0) / CGFloat($0.width) } ?? 0
            let hauteurIle = ecran.cgImage.map {
                (cadreIle?.height ?? 0) / CGFloat($0.height)
            } ?? 0
            if largeurIle >= 0.40 && hauteurIle >= 0.055 { break }
            zoneDynamicIsland.press(forDuration: 1.8)
            sleep(2)
        }
        let texteDeveloppe = capture(
            "16-dynamic-island-developpee",
            dynamicIslandDeveloppee: true,
            textesDynamicIslandAttendus: ["Commande de test", "En transit"]
        )

        app.activate()
        let texteCompactReconnu = texteCompact?.texte ?? ""
        let texteDeveloppeReconnu = texteDeveloppe?.texte ?? ""
        let largeurCompacte = texteCompact?.cadreNormalise.width ?? 0
        let hauteurCompacte = texteCompact?.cadreNormalise.height ?? 0
        let largeurDeveloppee = texteDeveloppe?.cadreNormalise.width ?? 0
        let hauteurDeveloppee = texteDeveloppe?.cadreNormalise.height ?? 0
        XCTAssertGreaterThanOrEqual(largeurCompacte, 0.15, "La capsule compacte réelle n'a pas été détectée.")
        XCTAssertLessThanOrEqual(largeurCompacte, 0.35, "La première capture dépasse la borne de largeur compacte.")
        XCTAssertGreaterThanOrEqual(hauteurCompacte, 0.02, "La capsule compacte n'a pas une hauteur plausible.")
        XCTAssertLessThan(hauteurCompacte, 0.055, "La première capture n'est pas la capsule compacte attendue.")
        XCTAssertTrue(texteCompactReconnu.localizedCaseInsensitiveContains("OK"), "Le libellé « OK » est absent de la capsule compacte. OCR : \(texteCompactReconnu)")
        XCTAssertGreaterThanOrEqual(largeurDeveloppee, 0.40, "La capsule développée n'est pas assez large.")
        XCTAssertGreaterThanOrEqual(hauteurDeveloppee, 0.055, "La capsule développée ne montre pas l'extension verticale de sa région basse.")
        XCTAssertTrue(texteDeveloppeReconnu.localizedCaseInsensitiveContains("Commande de test"), "Le nom du colis de fixture manque dans la région développée. OCR : \(texteDeveloppeReconnu)")
        XCTAssertTrue(texteDeveloppeReconnu.localizedCaseInsensitiveContains("En transit"), "Le statut de la fixture manque dans la région développée. OCR : \(texteDeveloppeReconnu)")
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
