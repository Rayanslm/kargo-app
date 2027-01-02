import XCTest
import UIKit
import CoreLocation
import MapKit
@testable import Kargo

final class KargoTests: XCTestCase {
    func testHauteurHeroStandardEtAdaptationAuxTaillesAccessibilite() {
        XCTAssertEqual(
            KargoHomeHeroMetrics.height(isCompactVertical: false, isAccessibilitySize: false),
            620,
            "La hauteur portrait doit correspondre à la cible validée du Hero."
        )
        XCTAssertEqual(
            KargoHomeHeroMetrics.height(isCompactVertical: true, isAccessibilitySize: false),
            344
        )
        let grandePolice = KargoHomeHeroMetrics.height(isCompactVertical: false, isAccessibilitySize: true)
        XCTAssertEqual(grandePolice, 640, "La variante accessibilité doit rester dans la plage verticale de référence.")
    }

    /// Un envoi Apple Watch antérieur, sans coordonnées de relais, doit rester lisible.
    func testPayloadWatchSansCoordonneesResteDecodable() throws {
        let ancien = #"{"id":"1","name":"Colis","carrier":"Colissimo","status":"in_transit","statusLabel":"En transit","progress":0.5,"location":"Reims","eta":""}"#
        let colis = try JSONDecoder().decode(KargoWatchParcel.self, from: Data(ancien.utf8))
        XCTAssertNil(colis.relayLatitude)
        XCTAssertNil(colis.relayLongitude)
    }



    func testLiveActivityMetadataStaleDateEtRelevanceScore() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(LiveActivityManager.staleDate(maintenant: now), now.addingTimeInterval(4 * 3600))
        let colis = Colis(numeroSuivi: "6A12345678901", nom: "Colis", marchand: "Boutique", transporteurId: "colissimo", statut: .inTransit, progression: 0.5, lieuActuel: "Reims", etapes: [])
        XCTAssertEqual(LiveActivityManager.relevanceScore(pour: colis), 65.0)
        let retrait = Colis(numeroSuivi: "6A12345678902", nom: "Retrait", marchand: "Boutique", transporteurId: "colissimo", statut: .readyForPickup, progression: 0.95, lieuActuel: "Reims", etapes: [], codeRetrait: "482910")
        XCTAssertEqual(LiveActivityManager.relevanceScore(pour: retrait), 120.0)
        XCTAssertEqual(LiveActivityManager.staleDate(maintenant: now).timeIntervalSince(now), 4 * 3600, accuracy: 0.001)
    }

    func testWatchPayloadFieldsEtRetrocompatibilite() throws {
        let legacy = #"{"id":"1","name":"Colis","carrier":"Colissimo","status":"in_transit","statusLabel":"En transit","progress":0.5,"location":"Reims","eta":""}"#
        let old = try JSONDecoder().decode(KargoWatchParcel.self, from: Data(legacy.utf8))
        XCTAssertNil(old.carrierId)
        let parcel = KargoWatchParcel(id: "2", name: "Retrait", carrier: "Chronopost", status: "readyForPickup", statusLabel: "À retirer", progress: 1, location: "Relais", eta: "", pickupCode: "482910", pickupMode: "Point relais", carrierId: "chronopost", carrierName: "Chronopost", pickupDeadline: "31 déc.", updatedAt: Date())
        let decoded = try JSONDecoder().decode(KargoWatchParcel.self, from: JSONEncoder().encode(parcel))
        XCTAssertEqual(decoded.carrierId, "chronopost")
        XCTAssertEqual(decoded.pickupCode, "482910")
        XCTAssertEqual(decoded.pickupDeadline, "31 déc.")
        XCTAssertNotNil(decoded.updatedAt)
    }

    func testDetectionModeTransportExpliciteAvionEtBateau() {
        XCTAssertEqual(ModeTransportCarte.detecter(dans: "Départ par avion depuis l'aéroport"), .avion)
        XCTAssertEqual(ModeTransportCarte.detecter(dans: "Embarqué sur le ferry au port"), .bateau)
        XCTAssertNil(ModeTransportCarte.detecter(dans: "Colis en cours de traitement au centre logistique"))
    }

    func testAnimationVehiculeEstAdapteeAuModeDeTransport() {
        XCTAssertGreaterThan(ModeTransportCarte.avion.amplitudeInclinaison, ModeTransportCarte.voiture.amplitudeInclinaison)
        XCTAssertGreaterThan(ModeTransportCarte.bateau.amplitudeVerticale, ModeTransportCarte.camion.amplitudeVerticale)
        XCTAssertGreaterThan(ModeTransportCarte.avion.amplitudeHorizontale, ModeTransportCarte.voiture.amplitudeHorizontale)
        XCTAssertGreaterThan(ModeTransportCarte.avion.amplitudeVerticale, 2.0, "L’avion doit avoir un mouvement de vol visible.")
        XCTAssertGreaterThan(ModeTransportCarte.voiture.amplitudeHorizontale, 1.5, "La voiture doit avoir un roulement perceptible sur le trajet.")
        XCTAssertLessThan(ModeTransportCarte.voiture.amplitudeVerticale, 1.0, "La voiture ne doit pas sautiller comme l’avion.")
        XCTAssertGreaterThan(ModeTransportCarte.bateau.amplitudeInclinaison, ModeTransportCarte.voiture.amplitudeInclinaison)
        XCTAssertNotEqual(ModeTransportCarte.avion.dureeAnimation, ModeTransportCarte.voiture.dureeAnimation)
    }

    // MARK: - Présentation cartographique du trajet

    func testRouteColisPresentationSepareParcoursEtTrajetRestantAvecGPSRecent() {
        let route = [
            CLLocationCoordinate2D(latitude: 49.0, longitude: 5.0),
            CLLocationCoordinate2D(latitude: 49.0, longitude: 5.2),
            CLLocationCoordinate2D(latitude: 49.0, longitude: 5.4)
        ]
        let gps = CLLocationCoordinate2D(latitude: 49.0005, longitude: 5.3)
        let presentation = RouteColisPresentation(
            route: route,
            positionGPS: gps
        )

        XCTAssertEqual(presentation.parcouru.count, 3)
        XCTAssertEqual(presentation.restant.count, 2)
        XCTAssertEqual(presentation.parcouru.last?.longitude ?? 0, gps.longitude, accuracy: 0.0001)
        XCTAssertEqual(presentation.restant.first?.longitude ?? 0, gps.longitude, accuracy: 0.0001)
        XCTAssertEqual(presentation.restant.first?.latitude ?? 0, route.last?.latitude ?? 0, accuracy: 0.0001)
        XCTAssertNotEqual(presentation.restant.first?.latitude ?? 0, gps.latitude, accuracy: 0.00001)
    }

    func testRouteColisPresentationNeProjettePasDeTrajetRestantSansGPSMemeAvecRelais() {
        let route = [
            CLLocationCoordinate2D(latitude: 49.0, longitude: 5.0),
            CLLocationCoordinate2D(latitude: 49.1, longitude: 5.1)
        ]
        let relais = CLLocationCoordinate2D(latitude: 49.2, longitude: 5.2)
        let presentation = RouteColisPresentation(
            route: route,
            positionGPS: nil
        )

        XCTAssertEqual(presentation.parcouru.count, route.count)
        XCTAssertTrue(presentation.restant.isEmpty)
        XCTAssertFalse(presentation.parcouru.contains { abs($0.latitude - relais.latitude) < 0.0001 })
    }

    func testRouteColisPresentationGardeLeFuturSurLaGeometrieConnueAvecGPSAligne() {
        let route = [
            CLLocationCoordinate2D(latitude: 49.0, longitude: 5.0),
            CLLocationCoordinate2D(latitude: 49.0, longitude: 5.2)
        ]
        let gps = CLLocationCoordinate2D(latitude: 49.0, longitude: 5.15)
        let relais = CLLocationCoordinate2D(latitude: 49.0, longitude: 5.5)
        let presentation = RouteColisPresentation(
            route: route,
            positionGPS: gps
        )

        XCTAssertGreaterThanOrEqual(presentation.restant.count, 2)
        XCTAssertEqual(presentation.restant.first?.longitude ?? 0, gps.longitude, accuracy: 0.0001)
        XCTAssertEqual(presentation.restant.last?.longitude ?? 0, route.last?.longitude ?? 0, accuracy: 0.0001)
        XCTAssertFalse(presentation.restant.contains { abs($0.longitude - relais.longitude) < 0.0001 })
        XCTAssertFalse(presentation.parcouru.contains { abs($0.longitude - relais.longitude) < 0.0001 })
    }

    func testRouteColisPresentationNeProjettePasVersRelaisAvecGPSNonAligneOuInvalide() {
        let route = [
            CLLocationCoordinate2D(latitude: 49.0, longitude: 5.0),
            CLLocationCoordinate2D(latitude: 49.0, longitude: 5.2)
        ]
        let relais = CLLocationCoordinate2D(latitude: 49.0, longitude: 5.5)
        let gpsEloigne = RouteColisPresentation(
            route: route,
            positionGPS: CLLocationCoordinate2D(latitude: 49.5, longitude: 5.1)
        )
        let gpsInvalide = RouteColisPresentation(
            route: route,
            positionGPS: CLLocationCoordinate2D(latitude: 95, longitude: 5.1)
        )

        XCTAssertTrue(gpsEloigne.restant.isEmpty)
        XCTAssertTrue(gpsInvalide.restant.isEmpty)
        XCTAssertEqual(gpsEloigne.parcouru.count, route.count)
        XCTAssertFalse(gpsEloigne.parcouru.contains { abs($0.longitude - relais.longitude) < 0.0001 })
    }

    func testRouteColisPresentationNeFabriquePasDeTrajetRestantSansDestination() {
        let route = [
            CLLocationCoordinate2D(latitude: 49.0, longitude: 5.0),
            CLLocationCoordinate2D(latitude: 49.1, longitude: 5.1)
        ]
        let presentation = RouteColisPresentation(
            route: route,
            positionGPS: nil
        )

        XCTAssertEqual(presentation.parcouru.count, route.count)
        XCTAssertTrue(presentation.restant.isEmpty)
    }

    func testRouteColisPresentationNeFabriquePasDeSegmentDirectSansGeometrieConnue() {
        let gps = CLLocationCoordinate2D(latitude: 49.0, longitude: 5.15)
        let presentation = RouteColisPresentation(route: [], positionGPS: gps)
        let routeUnPoint = CLLocationCoordinate2D(latitude: 49.0, longitude: 5.2)
        let presentationUnPoint = RouteColisPresentation(route: [routeUnPoint], positionGPS: gps)

        XCTAssertTrue(presentation.parcouru.isEmpty)
        XCTAssertTrue(presentation.restant.isEmpty)
        XCTAssertEqual(presentationUnPoint.parcouru.count, 1)
        XCTAssertTrue(presentationUnPoint.restant.isEmpty)
    }

    func testPositionLivreurDistincteResteVisiblePendantAnimationSaufChevauchement() {
        let gps = CLLocationCoordinate2D(latitude: 48.86, longitude: 2.36)
        let positionLoin = CLLocationCoordinate2D(latitude: 48.87, longitude: 2.37)

        let visiblePendantAnimation = KargoHeroRouteGeometry.positionLivreurVisibleSansDoublon(
            gps: gps,
            positionAnimee: positionLoin,
            opaciteAnimation: 1
        )
        let masquePendantFonduFaible = KargoHeroRouteGeometry.positionLivreurVisibleSansDoublon(
            gps: gps,
            positionAnimee: gps,
            opaciteAnimation: 0.05
        )
        let visibleSansAnimation = KargoHeroRouteGeometry.positionLivreurVisibleSansDoublon(
            gps: gps,
            positionAnimee: gps,
            opaciteAnimation: 0
        )

        XCTAssertEqual(visiblePendantAnimation?.latitude ?? 0, gps.latitude, accuracy: 0.0001)
        XCTAssertNil(masquePendantFonduFaible)
        XCTAssertEqual(visibleSansAnimation?.longitude ?? 0, gps.longitude, accuracy: 0.0001)
    }

    func testCameraHeroIgnoreGPSRecentQuandSuiviLivreurMasque() {
        let maintenant = Date(timeIntervalSince1970: 1_800_000_000)
        let positionColis = CLLocationCoordinate2D(latitude: 48.84, longitude: 2.30)
        let positionGPS = CLLocationCoordinate2D(latitude: 48.86, longitude: 2.32)

        let gpsMasque = KargoHeroRouteGeometry.positionLivreurRecenteVisible(
            suiviVisible: false,
            gps: positionGPS,
            dernierePosition: maintenant,
            maintenant: maintenant
        )
        XCTAssertNil(gpsMasque, "Un GPS récent ne doit pas piloter la caméra si le statut masque le suivi livreur.")
        let regionMasquee = KargoHeroCameraRegion.calculer(
            pointsParcours: [positionColis],
            coordonneeColis: positionColis,
            dernierScan: nil,
            relais: nil,
            livreurVisible: gpsMasque
        )
        XCTAssertEqual(regionMasquee.center.latitude, positionColis.latitude, accuracy: 0.0001)
        XCTAssertEqual(regionMasquee.center.longitude, positionColis.longitude, accuracy: 0.0001)

        let gpsVisible = KargoHeroRouteGeometry.positionLivreurRecenteVisible(
            suiviVisible: true,
            gps: positionGPS,
            dernierePosition: maintenant,
            maintenant: maintenant
        )
        let regionVisible = KargoHeroCameraRegion.calculer(
            pointsParcours: [positionColis, positionGPS],
            coordonneeColis: positionColis,
            dernierScan: nil,
            relais: nil,
            livreurVisible: gpsVisible
        )
        XCTAssertEqual(regionVisible.center.latitude, positionGPS.latitude, accuracy: 0.0001)
        XCTAssertEqual(regionVisible.center.longitude, positionGPS.longitude, accuracy: 0.0001)
    }

    func testHeroGardeGPSCommeMarqueurSepareAvecUnSeulScanSous12Km() {
        let scan = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        let gps = CLLocationCoordinate2D(latitude: 48.9, longitude: 2.3522)
        let distanceScanGPS = CLLocation(latitude: scan.latitude, longitude: scan.longitude)
            .distance(from: CLLocation(latitude: gps.latitude, longitude: gps.longitude))
        let colis = Colis(
            numeroSuivi: "GPS-UN-SCAN",
            nom: "Colis scan unique",
            marchand: "Test",
            transporteurId: "laposte",
            statut: .outForDelivery,
            progression: 0.85,
            lieuActuel: "En livraison",
            etapes: [
                EtapeColis(
                    date: Date(timeIntervalSince1970: 1),
                    titre: "Dernier scan",
                    detail: "",
                    lieu: "",
                    statut: .outForDelivery,
                    latitude: scan.latitude,
                    longitude: scan.longitude
                )
            ],
            suiviLivreur: SuiviLivreur(
                latitude: gps.latitude,
                longitude: gps.longitude,
                arretsRestants: nil,
                creneau: nil,
                urlSuiviEnDirect: nil,
                source: nil,
                dernierePositionDate: Date()
            )
        )

        let points = KargoHeroRouteGeometry.pointsParcours(pour: colis)
        let presentation = RouteColisPresentation(route: points, positionGPS: gps)

        XCTAssertLessThan(distanceScanGPS, RouteColisPresentation.distanceMaxProjectionGPS)
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points.first?.latitude ?? 0, scan.latitude, accuracy: 0.0001)
        XCTAssertNotEqual(points.first?.latitude ?? 0, gps.latitude, accuracy: 0.0001)
        XCTAssertTrue(presentation.restant.isEmpty)
    }

    func testHeroNeRaccordePasGPSQuandScanEstEntre12Et90Km() {
        let gps = CLLocationCoordinate2D(latitude: 49.1, longitude: 2.45)
        let scanFinal = CLLocationCoordinate2D(latitude: 48.9, longitude: 2.4)
        let distanceScanGPS = CLLocation(latitude: scanFinal.latitude, longitude: scanFinal.longitude)
            .distance(from: CLLocation(latitude: gps.latitude, longitude: gps.longitude))
        let colis = Colis(
            numeroSuivi: "GPS-DISTANT-12-90",
            nom: "Colis GPS distant",
            marchand: "Test",
            transporteurId: "laposte",
            statut: .outForDelivery,
            progression: 0.85,
            lieuActuel: "En livraison",
            etapes: [
                EtapeColis(
                    date: Date(timeIntervalSince1970: 1),
                    titre: "Scan précédent",
                    detail: "",
                    lieu: "",
                    statut: .inTransit,
                    latitude: 48.85,
                    longitude: 2.35
                ),
                EtapeColis(
                    date: Date(timeIntervalSince1970: 2),
                    titre: "Dernier scan",
                    detail: "",
                    lieu: "",
                    statut: .outForDelivery,
                    latitude: scanFinal.latitude,
                    longitude: scanFinal.longitude
                )
            ],
            suiviLivreur: SuiviLivreur(
                latitude: gps.latitude,
                longitude: gps.longitude,
                arretsRestants: nil,
                creneau: nil,
                urlSuiviEnDirect: nil,
                source: nil,
                dernierePositionDate: Date()
            )
        )

        let points = KargoHeroRouteGeometry.pointsParcours(pour: colis)

        XCTAssertGreaterThan(distanceScanGPS, RouteColisPresentation.distanceMaxProjectionGPS)
        XCTAssertLessThan(distanceScanGPS, 90_000)
        XCTAssertEqual(points.count, 2)
        XCTAssertEqual(points.last?.latitude ?? 0, scanFinal.latitude, accuracy: 0.0001)
        XCTAssertNotEqual(points.last?.latitude ?? 0, gps.latitude, accuracy: 0.0001)
    }

    func testCarteMasqueColisUniquementQuandRelaisAffichableEtDedoublonneDestinations() {
        let relais = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        func colis(id: UUID, statut: StatutColis, relais: CLLocationCoordinate2D) -> Colis {
            Colis(
                id: id,
                numeroSuivi: "PIN-\(id.uuidString)",
                nom: "Colis carte",
                marchand: "Test",
                transporteurId: "laposte",
                statut: statut,
                progression: 0.8,
                lieuActuel: "Test",
                etapes: [],
                pickupLat: relais.latitude,
                pickupLon: relais.longitude
            )
        }

        let premier = colis(id: UUID(uuidString: "00000000-0000-0000-0000-000000000011")!, statut: .readyForPickup, relais: relais)
        let doublon = colis(id: UUID(uuidString: "00000000-0000-0000-0000-000000000012")!, statut: .readyForPickup, relais: relais)
        let transitSansRelaisAffichable = colis(id: UUID(uuidString: "00000000-0000-0000-0000-000000000013")!, statut: .inTransit, relais: relais)
        let autreRelais = CLLocationCoordinate2D(latitude: relais.latitude + 0.0001, longitude: relais.longitude)
        let premierAutreRelais = colis(id: UUID(uuidString: "00000000-0000-0000-0000-000000000014")!, statut: .readyForPickup, relais: autreRelais)
        let representantRelaisPartage = [premier, doublon].min { $0.id.uuidString < $1.id.uuidString }!
        let autreColisMemeRelais = representantRelaisPartage.id == premier.id ? doublon : premier
        let coordonneeColis = CLLocationCoordinate2D(latitude: relais.latitude, longitude: relais.longitude)
        let items = [transitSansRelaisAffichable, premier, doublon, premierAutreRelais]
        let positionGroupe = CLLocationCoordinate2D(latitude: relais.latitude, longitude: relais.longitude)
        let positions = Dictionary(uniqueKeysWithValues: items.map { ($0.id, positionGroupe) })
        let clusters = KargoCarteRelaisPresentation.clustersParMembre(
            items: items,
            positions: positions,
            seuilMetres: 85
        )

        XCTAssertNotNil(KargoCarteRelaisPresentation.coordonneeAffichable(pour: premier))
        XCTAssertTrue(KargoCarteRelaisPresentation.masqueMarqueurColis(coordonneeColis, pour: premier))
        XCTAssertEqual(clusters[transitSansRelaisAffichable.id]?.count, items.count)
        XCTAssertEqual(clusters[premier.id]?.count, items.count)
        XCTAssertEqual(clusters[doublon.id]?.count, items.count)
        let relaisRendus = items.filter { item in
            return KargoCarteRelaisPresentation.estPremierRelaisPourDestination(pour: item, parmi: items)
        }
        XCTAssertEqual(Set(relaisRendus.map(\.id)), Set([representantRelaisPartage.id, premierAutreRelais.id]))
        XCTAssertTrue(KargoCarteRelaisPresentation.estPremierRelaisPourDestination(pour: representantRelaisPartage, parmi: items))
        XCTAssertFalse(KargoCarteRelaisPresentation.estPremierRelaisPourDestination(pour: autreColisMemeRelais, parmi: items))
        XCTAssertTrue(KargoCarteRelaisPresentation.estPremierRelaisPourDestination(pour: premierAutreRelais, parmi: items))
        XCTAssertNil(KargoCarteRelaisPresentation.coordonneeAffichable(pour: transitSansRelaisAffichable))
        XCTAssertFalse(KargoCarteRelaisPresentation.masqueMarqueurColis(coordonneeColis, pour: transitSansRelaisAffichable))
    }

    func testCarteDedoublonneDestinationPartageeEntreClustersDistincts() {
        func colis(id: UUID, relais: CLLocationCoordinate2D) -> Colis {
            Colis(
                id: id,
                numeroSuivi: "RELAIS-GLOBAL-\(id.uuidString)",
                nom: "Colis relais global",
                marchand: "Test",
                transporteurId: "laposte",
                statut: .readyForPickup,
                progression: 0.95,
                lieuActuel: "À retirer",
                etapes: [],
                pickupLat: relais.latitude,
                pickupLon: relais.longitude
            )
        }

        let relaisPartage = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        let relaisDistinct = CLLocationCoordinate2D(latitude: 51.5074, longitude: -0.1278)
        let premier = colis(id: UUID(uuidString: "00000000-0000-0000-0000-000000000021")!, relais: relaisPartage)
        let second = colis(id: UUID(uuidString: "00000000-0000-0000-0000-000000000022")!, relais: relaisPartage)
        let autreDestination = colis(id: UUID(uuidString: "00000000-0000-0000-0000-000000000023")!, relais: relaisDistinct)
        let representantRelaisPartage = [premier, second].min { $0.id.uuidString < $1.id.uuidString }!
        let items = [premier, second, autreDestination]
        let positions: [UUID: CLLocationCoordinate2D] = [
            premier.id: CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522),
            second.id: CLLocationCoordinate2D(latitude: 51.5074, longitude: -0.1278),
            autreDestination.id: CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.0060)
        ]
        let clusters = KargoCarteRelaisPresentation.clustersParMembre(
            items: items,
            positions: positions,
            seuilMetres: 1_000
        )
        let relaisRendus = items.filter {
            KargoCarteRelaisPresentation.estPremierRelaisPourDestination(pour: $0, parmi: items)
        }

        XCTAssertEqual(clusters[premier.id]?.count, 1)
        XCTAssertEqual(clusters[second.id]?.count, 1)
        XCTAssertEqual(clusters[autreDestination.id]?.count, 1)
        XCTAssertEqual(Set(relaisRendus.map(\.id)), Set([representantRelaisPartage.id, autreDestination.id]))
    }

    func testPinRelaisPartageOuvreChoixEtSelectionneColisNonLeader() {
        let relais = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        let idLeader = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let idNonLeader = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let positionLeader = CLLocationCoordinate2D(latitude: relais.latitude + 0.00005, longitude: relais.longitude)
        let positionNonLeader = CLLocationCoordinate2D(latitude: relais.latitude, longitude: relais.longitude - 0.00005)

        func colis(id: UUID, nom: String, position: CLLocationCoordinate2D) -> Colis {
            Colis(
                id: id,
                numeroSuivi: "PIN-PARTAGE-\(id.uuidString)",
                nom: nom,
                marchand: "Test",
                transporteurId: "laposte",
                statut: .outForDelivery,
                progression: 0.9,
                lieuActuel: "En livraison",
                etapes: [],
                pickupLat: relais.latitude,
                pickupLon: relais.longitude,
                suiviLivreur: SuiviLivreur(
                    latitude: position.latitude,
                    longitude: position.longitude,
                    arretsRestants: nil,
                    creneau: nil,
                    urlSuiviEnDirect: nil,
                    source: nil,
                    dernierePositionDate: Date()
                )
            )
        }

        let leader = colis(id: idLeader, nom: "Colis principal", position: positionLeader)
        let nonLeader = colis(id: idNonLeader, nom: "Colis secondaire", position: positionNonLeader)
        let items = [nonLeader, leader]
        let colisAssocies = KargoCarteRelaisPresentation.colisPourSelectionRelais(pour: leader, parmi: items)

        XCTAssertTrue(KargoCarteRelaisPresentation.masqueMarqueurColis(positionLeader, pour: leader))
        XCTAssertTrue(KargoCarteRelaisPresentation.masqueMarqueurColis(positionNonLeader, pour: nonLeader))
        XCTAssertTrue(KargoCarteRelaisPresentation.estPremierRelaisPourDestination(pour: leader, parmi: items))
        XCTAssertFalse(KargoCarteRelaisPresentation.estPremierRelaisPourDestination(pour: nonLeader, parmi: items))
        XCTAssertEqual(colisAssocies.map(\.id), [idLeader, idNonLeader])
        XCTAssertTrue(colisAssocies.count > 1)

        guard let choixNonLeader = colisAssocies.first(where: { $0.id == idNonLeader }),
              let selection = KargoCarteRelaisPresentation.identifiantsSelectionApresChoixRelais(
                  id: choixNonLeader.id,
                  parmi: colisAssocies
              ) else {
            XCTFail("Le pin partagé doit permettre de sélectionner le colis non leader.")
            return
        }
        XCTAssertEqual(selection.selectionId, idNonLeader)
        XCTAssertEqual(selection.selectionCarteId, idNonLeader)

        let label = KargoCarteRelaisPresentation.labelAccessibiliteRelais(
            pour: leader,
            parmi: items,
            selectionId: selection.selectionId
        )
        XCTAssertTrue(label.contains("Point relais partagé. 2 colis."))
        XCTAssertTrue(label.contains("Colis sélectionné : Colis secondaire"))
        XCTAssertFalse(label.contains("Colis sélectionné : Colis principal"))
        XCTAssertTrue(label.contains("Touchez pour choisir un autre colis."))
    }

    func testCarteDedoublonneRelaisDansUneToleranceCoordonneeBornee() {
        let destination = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        func colis(id: UUID, relais: CLLocationCoordinate2D) -> Colis {
            Colis(
                id: id,
                numeroSuivi: "SEUIL-RELAIS-\(id.uuidString)",
                nom: "Colis seuil relais",
                marchand: "Test",
                transporteurId: "laposte",
                statut: .readyForPickup,
                progression: 0.95,
                lieuActuel: "À retirer",
                etapes: [],
                pickupLat: relais.latitude,
                pickupLon: relais.longitude
            )
        }

        let memeRelaisDansLeSeuil = CLLocationCoordinate2D(
            latitude: destination.latitude + 0.000009,
            longitude: destination.longitude + 0.000009
        )
        let autreRelaisHorsSeuil = CLLocationCoordinate2D(
            latitude: destination.latitude + 0.000011,
            longitude: destination.longitude
        )
        let premier = colis(id: UUID(), relais: destination)
        let presqueIdentique = colis(id: UUID(), relais: memeRelaisDansLeSeuil)
        let distinct = colis(id: UUID(), relais: autreRelaisHorsSeuil)
        let items = [premier, presqueIdentique, distinct]
        let associes = KargoCarteRelaisPresentation.colisPourSelectionRelais(pour: premier, parmi: items)

        XCTAssertEqual(Set(associes.map(\.id)), Set([premier.id, presqueIdentique.id]))
        XCTAssertFalse(associes.contains(where: { $0.id == distinct.id }))
    }

    func testClusterCarteMasqueLeaderGardeEntreeVisiblePourMembreSansRelais() {
        let relais = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        let idLeader = UUID(uuidString: "00000000-0000-0000-0000-000000000031")!
        let idMembreVisible = UUID(uuidString: "00000000-0000-0000-0000-000000000032")!
        let positionLeader = CLLocationCoordinate2D(latitude: relais.latitude + 0.00005, longitude: relais.longitude)
        let positionMembre = CLLocationCoordinate2D(latitude: relais.latitude + 0.00006, longitude: relais.longitude)
        func suivi(_ position: CLLocationCoordinate2D) -> SuiviLivreur {
            SuiviLivreur(
                latitude: position.latitude,
                longitude: position.longitude,
                arretsRestants: nil,
                creneau: nil,
                urlSuiviEnDirect: nil,
                source: nil,
                dernierePositionDate: Date()
            )
        }
        let leader = Colis(
            id: idLeader,
            numeroSuivi: "CLUSTER-LEADER",
            nom: "Colis au relais",
            marchand: "Test",
            transporteurId: "laposte",
            statut: .outForDelivery,
            progression: 0.9,
            lieuActuel: "En livraison",
            etapes: [],
            pickupLat: relais.latitude,
            pickupLon: relais.longitude,
            suiviLivreur: suivi(positionLeader)
        )
        let membreVisible = Colis(
            id: idMembreVisible,
            numeroSuivi: "CLUSTER-MEMBRE",
            nom: "Colis sans relais",
            marchand: "Test",
            transporteurId: "laposte",
            statut: .inTransit,
            progression: 0.7,
            lieuActuel: "En transit",
            etapes: [],
            suiviLivreur: suivi(positionMembre)
        )
        let items = [membreVisible, leader]
        let positions: [UUID: CLLocationCoordinate2D] = [
            idLeader: positionLeader,
            idMembreVisible: positionMembre
        ]
        let clusters = KargoCarteRelaisPresentation.clustersParMembre(
            items: items,
            positions: positions,
            seuilMetres: 100
        )
        guard let cluster = clusters[idLeader],
              let representant = KargoCarteRelaisPresentation.representantVisibleDuCluster(
                  membres: cluster,
                  positions: positions
              ) else {
            XCTFail("Le cluster doit conserver un représentant visible et tapable.")
            return
        }

        XCTAssertTrue(KargoCarteRelaisPresentation.masqueMarqueurColis(positionLeader, pour: leader))
        XCTAssertNil(KargoCarteRelaisPresentation.coordonneeAffichable(pour: membreVisible))
        XCTAssertFalse(KargoCarteRelaisPresentation.masqueMarqueurColis(positionMembre, pour: membreVisible))
        XCTAssertEqual(representant.id, idMembreVisible)

        guard let prochain = KargoCarteRelaisPresentation.prochainColisDansCluster(
            cluster,
            selectionId: idLeader
        ) else {
            XCTFail("Le marqueur visible doit permettre de parcourir les membres du cluster.")
            return
        }
        let selection = KargoCarteRelaisPresentation.identifiantsSelection(pour: prochain.id)
        XCTAssertEqual(prochain.id, idMembreVisible)
        XCTAssertEqual(selection.selectionId, idMembreVisible)
        XCTAssertEqual(selection.selectionCarteId, idMembreVisible)

        let label = KargoCarteRelaisPresentation.labelAccessibiliteCluster(
            representant: representant,
            membres: cluster,
            selectionId: selection.selectionId
        )
        XCTAssertTrue(label.contains("Cluster de 2 colis."))
        XCTAssertTrue(label.contains("Colis sélectionné : Colis sans relais"))
        XCTAssertFalse(label.contains("Colis sélectionné : Colis au relais"))
    }

    func testClustersCarteAABCSontDeterministesEtSansChevauchement() {
        func colis(_ id: UUID) -> Colis {
            Colis(
                id: id,
                numeroSuivi: "CLUSTER-\(id.uuidString)",
                nom: "Colis cluster",
                marchand: "Test",
                transporteurId: "laposte",
                statut: .inTransit,
                progression: 0.5,
                lieuActuel: "En transit",
                etapes: []
            )
        }

        let a = colis(UUID())
        let b = colis(UUID())
        let c = colis(UUID())
        let items = [a, b, c]
        let permutations = [
            [a, b, c], [a, c, b], [b, a, c],
            [b, c, a], [c, a, b], [c, b, a]
        ]
        let positions: [UUID: CLLocationCoordinate2D] = [
            a.id: CLLocationCoordinate2D(latitude: 48, longitude: 2.0),
            b.id: CLLocationCoordinate2D(latitude: 48, longitude: 2.001),
            c.id: CLLocationCoordinate2D(latitude: 48, longitude: 2.002)
        ]
        func partition(_ ordre: [Colis]) -> [String] {
            let clusters = KargoCarteRelaisPresentation.clustersParMembre(
                items: ordre,
                positions: positions,
                seuilMetres: 100
            )
            return Set(ordre.compactMap { clusters[$0.id] }.map { groupe in
                groupe.map { $0.id.uuidString }.sorted().joined(separator: "|")
            }).sorted()
        }
        let partitions = permutations.map(partition)
        XCTAssertEqual(partitions.count, 6)
        XCTAssertTrue(partitions.dropFirst().allSatisfy { $0 == partitions[0] })

        let clusters = KargoCarteRelaisPresentation.clustersParMembre(
            items: items,
            positions: positions,
            seuilMetres: 100
        )
        let groupes = Array(Set(clusters.values.map { Set($0.map(\.id)) }))
        XCTAssertEqual(Set(clusters.keys), Set(items.map(\.id)))
        for index in groupes.indices {
            for autreIndex in groupes.indices where autreIndex > index {
                XCTAssertTrue(groupes[index].isDisjoint(with: groupes[autreIndex]))
            }
        }
    }

    func testHeroExclutRelaisFallbackAvecPINEtGPSPerime() {
        let relais = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        let colis = Colis(
            numeroSuivi: "PIN-TEST-1",
            nom: "Colis au relais",
            marchand: "Test",
            transporteurId: "laposte",
            statut: .outForDelivery,
            progression: 0.85,
            lieuActuel: "Point relais",
            etapes: [],
            codeRetrait: "123456",
            pickupLat: relais.latitude,
            pickupLon: relais.longitude,
            suiviLivreur: SuiviLivreur(
                latitude: 48.9,
                longitude: relais.longitude,
                arretsRestants: nil,
                creneau: nil,
                urlSuiviEnDirect: nil,
                source: nil,
                dernierePositionDate: Date().addingTimeInterval(-3_600)
            )
        )

        XCTAssertTrue(colis.aUnCodeRetrait)
        XCTAssertEqual(colis.coordonneeActuelle?.latitude ?? 0, relais.latitude, accuracy: 0.0001)
        XCTAssertTrue(KargoHeroRouteGeometry.pointsParcours(pour: colis).isEmpty)
    }

    // MARK: - 1. Couverture locale des 73 transporteurs

    func testCouvertureCompleteCatalogue73Transporteurs() {
        let tous = Transporteur.tous
        XCTAssertGreaterThanOrEqual(tous.count, 73, "Le catalogue doit contenir au moins 73 transporteurs")

        let couv = DirectTrackingEngine.couvertureCatalogue()
        XCTAssertEqual(couv.total, tous.count)
        XCTAssertEqual(couv.universel17Track, tous.count, "Tous les transporteurs doivent être mappés pour le relais 17TRACK")
        XCTAssertGreaterThanOrEqual(couv.directsPublics, 30, "Au moins 30 transporteurs doivent avoir un suivi direct public")
        XCTAssertGreaterThanOrEqual(couv.apiOfficielle, 5, "La Poste / Colissimo / Chronopost doivent supporter l'API officielle")

        for tr in tous {
            let mode = DirectTrackingEngine.modeSuiviLocal(pour: tr.id)
            XCTAssertFalse(mode.libelleCourt.isEmpty, "Mode local manquant pour \(tr.id)")
            let url = tr.url(pour: "TEST123456789")
            XCTAssertNotNil(url, "URL officielle manquante pour \(tr.id)")
        }
    }

    func testDetectionAutomatiqueTransporteurs() {
        XCTAssertEqual(Transporteur.detecter("6A12345678901").id, "colissimo")
        XCTAssertEqual(Transporteur.detecter("1Z999AA10123456784").id, "ups")
        XCTAssertEqual(Transporteur.detecter("DOFR9011039786805HD").id, "cainiao")
        XCTAssertEqual(Transporteur.detecter("XY123456789FR").id, "chronopost")
        XCTAssertEqual(Transporteur.detecter("3SABCD123456789").id, "postnl")
    }

    // MARK: - 2. Rétrocompatibilité Kargo 1.x & confidentialité PIN

    func testDecodageRetrocompatibleColisV1() throws {
        let jsonV1 = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "nom": "Casque Audio",
          "numeroSuivi": "6A12345678901",
          "transporteurId": "colissimo",
          "marchand": "Fnac",
          "statut": "in_transit",
          "progression": 0.55,
          "etapes": [],
          "dateAjout": 750000000,
          "derniereMaj": 750000000,
          "archive": false,
          "estDemo": false
        }
        """.data(using: .utf8)!

        let colis = try JSONDecoder().decode(Colis.self, from: jsonV1)
        XCTAssertEqual(colis.nom, "Casque Audio")
        XCTAssertNil(colis.suiviLivreur)
        XCTAssertNil(colis.preuveType)
        XCTAssertEqual(colis.typePreuveAffiche, .evenementTransporteur)
        XCTAssertTrue(colis.donneesAnciennes, "Un colis actif non rafraîchi depuis plus de 48 h doit être signalé comme ancien")

        let recentRef = Date().timeIntervalSinceReferenceDate
        let jsonV1Photo = """
        {
          "id": "22222222-2222-2222-2222-222222222222",
          "nom": "Retour veste",
          "numeroSuivi": "6A99988877766",
          "transporteurId": "colissimo",
          "marchand": "Vinted",
          "statut": "in_transit",
          "progression": 0.4,
          "etapes": [],
          "dateAjout": \(recentRef),
          "derniereMaj": \(recentRef),
          "archive": false,
          "estDemo": false,
          "preuveDepotFichier": "preuve_v1.jpg"
        }
        """.data(using: .utf8)!
        let colisPhoto = try JSONDecoder().decode(Colis.self, from: jsonV1Photo)
        XCTAssertNil(colisPhoto.preuveType)
        XCTAssertEqual(colisPhoto.typePreuveAffiche, .photoPersonnelle)
        XCTAssertFalse(colisPhoto.donneesAnciennes)
    }

    func testStatutRetourEtChampsOptionnelsSontRetrocompatibles() throws {
        let json = """
        {
          "id": "33333333-3333-3333-3333-333333333333",
          "nom": "Retour veste",
          "numeroSuivi": "6A12345678901",
          "transporteurId": "colissimo",
          "marchand": "Boutique",
          "statut": "in_transit",
          "progression": 0.5,
          "etapes": [],
          "dateAjout": 750000000,
          "derniereMaj": 750000000,
          "archive": false,
          "estDemo": false,
          "estRetour": true
        }
        """.data(using: .utf8)!
        let ancienRetour = try JSONDecoder().decode(Colis.self, from: json)
        XCTAssertEqual(ancienRetour.statutRetour, .aPreparer)
        XCTAssertNil(ancienRetour.dateLimiteRenvoi)
        XCTAssertNil(ancienRetour.dateEnvoiRetour)
        XCTAssertNil(ancienRetour.dateRemboursement)

        var suivi = ancienRetour
        suivi.statutRetour = .remboursementEnAttente
        suivi.dateLimiteRenvoi = Date(timeIntervalSince1970: 1_800_000_000)
        suivi.dateEnvoiRetour = Date(timeIntervalSince1970: 1_800_000_100)
        suivi.dateRemboursement = nil
        let encode = try JSONEncoder().encode(suivi)
        let decode = try JSONDecoder().decode(Colis.self, from: encode)
        XCTAssertEqual(decode.statutRetour, .remboursementEnAttente)
        XCTAssertEqual(decode.dateLimiteRenvoi, suivi.dateLimiteRenvoi)
        XCTAssertEqual(decode.dateEnvoiRetour, suivi.dateEnvoiRetour)
        XCTAssertNil(decode.dateRemboursement)
    }

    func testMasquagePinParDefautActive() {
        let key = KargoReglagesPartages.masquerPinVerrouilleKey
        let prev = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.removeObject(forKey: key)
        defer {
            if let prev { UserDefaults.standard.set(prev, forKey: key) }
        }
        XCTAssertTrue(KargoReglagesPartages.masquerPinVerrouille, "Le PIN doit être masqué par défaut sur l'écran verrouillé")
        let snap = WidgetSnapshot(misAJour: Date(), nbActifs: 1, nbEnLivraison: 0, nbLivres: 0, items: [])
        XCTAssertTrue(snap.masquerPinVerrouille)

        // Un colis avec PIN hors des cinq lignes du widget reste disponible aux App Intents.
        let pinItem = WidgetColisItem(
            id: "pin-prioritaire",
            nom: "Colis relais hors liste",
            transporteur: "Mondial Relay",
            symbole: "shippingbox",
            statutRaw: StatutColis.outForDelivery.rawValue,
            statutLibelle: "Disponible au relais",
            progression: 0.9,
            lieu: "Relais",
            eta: "",
            codeRetrait: "482910",
            relaisAdresse: "12 rue du Relais, Longwy"
        )
        let snapshotAvecPin = WidgetSnapshot(
            misAJour: Date(), nbActifs: 6, nbEnLivraison: 1, nbLivres: 0,
            items: [], codeRetraitPrioritaire: pinItem
        )
        XCTAssertEqual(snapshotAvecPin.meilleurItemAvecCodeRetrait?.codeRetrait, "482910")
        XCTAssertEqual(snapshotAvecPin.meilleurItemPourItineraire?.relaisAdresse, "12 rue du Relais, Longwy")
    }

    func testInterpolationCoordonneesAfficheesEstContinueEtBorneLaFraction() {
        let depart = CoordonneesColisAffichees(CLLocationCoordinate2D(latitude: 49.0, longitude: 5.0))
        let cible = CoordonneesColisAffichees(CLLocationCoordinate2D(latitude: 50.0, longitude: 7.0))

        let milieu = depart.interpoler(vers: cible, fraction: 0.5)
        XCTAssertEqual(milieu.latitude, 49.5, accuracy: 0.0001)
        XCTAssertEqual(milieu.longitude, 6.0, accuracy: 0.0001)
        XCTAssertEqual(depart.interpoler(vers: cible, fraction: -1).latitude, depart.latitude, accuracy: 0.0001)
        XCTAssertEqual(depart.interpoler(vers: cible, fraction: 2).longitude, cible.longitude, accuracy: 0.0001)
    }

    func testLimiteLiveActivitiesAutoriseTroisEtRefuseLaQuatrieme() {
        XCTAssertTrue(LiveActivityManager.peutAjouterLiveActivity(nombreActives: 2))
        XCTAssertFalse(LiveActivityManager.peutAjouterLiveActivity(nombreActives: 3))
        XCTAssertTrue(LiveActivityManager.peutAjouterLiveActivity(nombreActives: 2, nombreEnCreation: 0))
        XCTAssertFalse(LiveActivityManager.peutAjouterLiveActivity(nombreActives: 2, nombreEnCreation: 1))
        XCTAssertFalse(LiveActivityManager.peutAjouterLiveActivity(nombreActives: -1))
    }

    // MARK: - 3. Géocodeur local & suivi livreur honnête

    func testGeocodeurLocalHubsFrancaisEtInternationaux() {
        XCTAssertNotNil(LocalGeocoder.matchKnownHub("Plateforme Roissy CDG"))
        XCTAssertNotNil(LocalGeocoder.matchKnownHub("Centre de tri Lyon"))
        XCTAssertNotNil(LocalGeocoder.matchKnownHub("Shenzhen Sorting Center"))
        XCTAssertNotNil(LocalGeocoder.matchKnownHub("Liege Airport"))
        XCTAssertNil(LocalGeocoder.matchKnownHub(""))
    }

    func testSuiviLivreurSansGPSInvente() {
        let drvSansGPS = SuiviLivreur(
            latitude: nil,
            longitude: nil,
            arretsRestants: 3,
            creneau: "14h00 - 16h00",
            urlSuiviEnDirect: "https://www.chronopost.fr/tracking",
            source: "Chronopost",
            dernierePositionDate: nil
        )
        XCTAssertNil(drvSansGPS.coordonnee, "Aucune coordonnée GPS ne doit être inventée")
        XCTAssertTrue(drvSansGPS.aInfosUtiles)
        XCTAssertNotNil(drvSansGPS.urlEnDirect)
    }

    // MARK: - 4. Moteur IA local

    func testPredictionIALocaleValide() {
        let colis = Colis(
            numeroSuivi: "DOFR9011039786805HD",
            nom: "Clavier mécanique",
            marchand: "AliExpress",
            transporteurId: "cainiao",
            statut: .inTransit,
            progression: 0.62,
            lieuActuel: "Roissy CDG",
            etapes: [
                EtapeColis(date: Date().addingTimeInterval(-3600 * 6), titre: "Arrivé en France", detail: "Dédouanement terminé", lieu: "Roissy CDG", statut: .inTransit, latitude: 49.0097, longitude: 2.5479)
            ]
        )
        let pred = LocalAIPredictionEngine.predireLocalement(colis: colis)
        XCTAssertFalse(pred.estGemini)
        XCTAssertFalse(pred.dateEstimeeIA.isEmpty)
        XCTAssertGreaterThanOrEqual(pred.confiance, 35)
        XCTAssertLessThanOrEqual(pred.confiance, 95)
        XCTAssertFalse(pred.etapes.isEmpty)
    }

    func testStatutEffectifSuitLeDernierEvenementEtMasqueLeSuiviLivreurAuRelais() {
        let ancien = Date(timeIntervalSince1970: 1_700_000_000)
        let recent = Date(timeIntervalSince1970: 1_700_003_600)
        let colis = Colis(
            numeroSuivi: "6A12345678901",
            nom: "Colis relais",
            marchand: "Boutique",
            transporteurId: "colissimo",
            statut: .outForDelivery,
            progression: 0.85,
            lieuActuel: "Centre de distribution",
            etapes: [
                EtapeColis(date: recent, titre: "Disponible en point relais", detail: "Votre colis est disponible au point relais.", lieu: "Relais", statut: .outForDelivery),
                EtapeColis(date: ancien, titre: "En cours de livraison", detail: "Colis dans la tournée.", lieu: "Ville", statut: .outForDelivery)
            ],
            codeRetrait: "482910",
            noteRelais: "12 rue du Relais"
        )

        XCTAssertEqual(colis.statutEffectif, .readyForPickup)
        XCTAssertTrue(colis.estDisponibleRetrait)
        XCTAssertFalse(colis.afficheSuiviLivreur)
        XCTAssertFalse(colis.affichePredictionLivraison)
        XCTAssertEqual(colis.dateDernierEvenement, recent)
    }

    func testClassificationDisponibleEnPointRelaisNEstPasEnLivraison() {
        let formulations = [
            "Disponible en point relais",
            "Votre colis est disponible au point relais",
            "Mis à disposition au relais",
            "Prêt à être retiré",
            "Ready for pickup",
            "Available for collection",
            "Delivered to the parcel shop",
            "Available at the locker"
        ]
        for texte in formulations {
            XCTAssertEqual(DirectTrackingEngine.classifyStatus(texte).status, .readyForPickup, "Statut incorrect pour : \\(texte)")
        }
    }

    func testClassificationLivreurResteDistincteDuRetrait() {
        XCTAssertEqual(DirectTrackingEngine.classifyStatus("En cours de livraison").status, .outForDelivery)
        XCTAssertEqual(DirectTrackingEngine.classifyStatus("Out for delivery with courier").status, .outForDelivery)
        XCTAssertEqual(DirectTrackingEngine.classifyStatus("Retiré au point relais").status, .delivered)
    }

    func testStatutEffectifUtiliseLeDernierEvenementChronologique() {
        let ancien = Date(timeIntervalSince1970: 1_700_000_000)
        let recent = Date(timeIntervalSince1970: 1_700_003_600)
        let colis = Colis(
            numeroSuivi: "6A12345678902",
            nom: "Colis en transit",
            marchand: "Boutique",
            transporteurId: "colissimo",
            statut: .delivered,
            progression: 1,
            lieuActuel: "Ancien lieu",
            etapes: [
                EtapeColis(date: ancien, titre: "Livré", detail: "", lieu: "Ancien lieu", statut: .delivered),
                EtapeColis(date: recent, titre: "En transit", detail: "Arrivé sur plateforme", lieu: "Nouveau lieu", statut: .inTransit)
            ]
        )
        XCTAssertEqual(colis.statutEffectif, .inTransit)
        XCTAssertEqual(colis.dernierEvenement?.lieu, "Nouveau lieu")
    }

    // MARK: - 5. Parseur Gmail & collage manuel

    func testExtractionEmailColleAvecPinEtLivreur() {
        let texte = """
        Objet : Votre colis Chronopost est en cours de livraison
        Numéro de suivi : XY123456789FR
        Créneau prévu entre 14h00 et 16h00. Plus que 4 arrêts avant votre adresse.
        Code de retrait : 482910
        Suivez votre livreur : https://www.chronopost.fr/tracking-no-cms/suivi-page?listeNumerosLT=XY123456789FR
        """
        let resultats = GmailEmailParser.parsePastedText(texte)
        XCTAssertEqual(resultats.count, 1)
        let item = resultats[0]
        XCTAssertEqual(item.tracking_number, "XY123456789FR")
        XCTAssertEqual(item.carrier, "chronopost")
        XCTAssertEqual(item.pickup_code, "482910")
        XCTAssertEqual(item.stops_remaining, 4)
        XCTAssertNotNil(item.live_tracking_url)
    }

    // MARK: - 6. Sauvegarde portable v2 & diagnostic CloudKit SideStore

    func testSauvegardePortableV2AllerRetour() throws {
        let c = Colis(
            numeroSuivi: "6A98765432100",
            nom: "Chaussures Running",
            marchand: "Nike",
            transporteurId: "colissimo",
            statut: .outForDelivery,
            progression: 0.88,
            lieuActuel: "Paris",
            etapes: [],
            preuveType: .documentOfficiel
        )
        let data = try CloudSyncService.creerSauvegardePortable(colis: [c], tombstones: [:], inclurePreuves: false)
        let decoded = try CloudSyncService.decoderSauvegardePortable(data)
        XCTAssertEqual(decoded.version, 2)
        XCTAssertEqual(decoded.parcels.count, 1)
        XCTAssertEqual(decoded.parcels.first?.numeroSuivi, "6A98765432100")
        XCTAssertEqual(decoded.parcels.first?.preuveType, .documentOfficiel)
        XCTAssertFalse(CloudSyncService.cloudKitDisponibleDansBuild, "CloudKit doit être désactivé sur build SideStore par défaut")
    }

    // MARK: - 7. Cohérence chargement/suppression démos

    @MainActor
    func testChargementEtSuppressionDemosCoherent() {
        let store = KargoStore(pourTests: true)
        store.supprimerDemos(silencieux: true)
        let avant = store.colis.count

        store.chargerDemos()
        XCTAssertEqual(store.colis.count, avant + 3)
        XCTAssertEqual(store.colisNonArchives.filter(\.estDemo).count, 3)
        XCTAssertTrue(store.aDesDemos)

        // Relance idempotente sans duplication
        store.chargerDemos()
        XCTAssertEqual(store.colis.filter(\.estDemo).count, 3)

        // Suppression propre
        store.supprimerDemos(silencieux: true)
        XCTAssertEqual(store.colis.count, avant)
        XCTAssertFalse(store.aDesDemos)
    }

    // MARK: - 8. Photos de preuve de livraison transporteur (POD)

    func testFiltrageURLsPhotoLivraisonRejetteLogosEtPixels() {
        // Vraie photo POD acceptée
        XCTAssertTrue(DirectTrackingEngine.estURLPhotoLivraisonValide("https://cdn.chronopost.fr/pod/2026/XY123456789FR-delivery-photo.jpg"))
        XCTAssertTrue(DirectTrackingEngine.estURLPhotoLivraisonValide("https://assets.dpd.fr/proof-of-delivery/photo_88291.webp?sig=abc123"))

        // Logos, icônes, tracking pixels et schémas non-HTTP rejetés
        XCTAssertFalse(DirectTrackingEngine.estURLPhotoLivraisonValide("https://www.chronopost.fr/assets/logo-chronopost.png"))
        XCTAssertFalse(DirectTrackingEngine.estURLPhotoLivraisonValide("https://cdn.carrier.com/icons/facebook-icon.png"))
        XCTAssertFalse(DirectTrackingEngine.estURLPhotoLivraisonValide("https://track.sendgrid.net/wf/open?upn=pixel1x1"))
        XCTAssertFalse(DirectTrackingEngine.estURLPhotoLivraisonValide("https://example.com/spacer.gif"))
        XCTAssertFalse(DirectTrackingEngine.estURLPhotoLivraisonValide("https://example.com/banner-promo.svg"))
        XCTAssertFalse(DirectTrackingEngine.estURLPhotoLivraisonValide("javascript:alert(1)"))
        XCTAssertFalse(DirectTrackingEngine.estURLPhotoLivraisonValide(""))
    }

    func testExtractionPODDepuisJSONTransporteur() {
        let payload: [String: Any] = [
            "tracking": [
                "status": "Delivered",
                "proofOfDelivery": [
                    "photoUrl": "https://cdn.ups.com/pod/1Z999AA10123456784_porch.jpg",
                    "portalUrl": "https://www.ups.com/track?tracknum=1Z999AA10123456784",
                    "location": "Déposé devant la porte d'entrée"
                ]
            ]
        ]
        let res = DirectTrackingEngine.extrairePreuvePhotoDepuisJSON(payload, source: "UPS")
        XCTAssertEqual(res.photoURL, "https://cdn.ups.com/pod/1Z999AA10123456784_porch.jpg")
        XCTAssertEqual(res.portalURL, "https://www.ups.com/track?tracknum=1Z999AA10123456784")
        XCTAssertNotNil(res.caption)
    }

    func testExtractionPODDepuisEmailHTMLFiltreLogoEtPixel() {
        let html = """
        <html><body>
          <img src="https://cdn.dhl.com/brand/logo-dhl.png" width="140" height="32" alt="DHL Logo" />
          <img src="https://track.dhl.com/open/pixel.gif" width="1" height="1" />
          <p>Votre colis DHL a été livré devant votre porte d'entrée.</p>
          <img src="https://pod-images.dhl.com/deliveries/2026/proof_of_delivery_99123.jpg" width="640" height="480" alt="Photo de livraison" />
          <a href="https://www.dhl.com/fr-fr/home/tracking/pod.html?id=99123">Voir la preuve de livraison officielle</a>
        </body></html>
        """
        let plain = "Votre colis DHL a été livré devant votre porte d'entrée."
        let links = ["https://www.dhl.com/fr-fr/home/tracking/pod.html?id=99123"]
        let pod = GmailEmailParser.extractDeliveryPhoto(htmlBody: html, plainText: plain, links: links)
        XCTAssertEqual(pod.photoURL, "https://pod-images.dhl.com/deliveries/2026/proof_of_delivery_99123.jpg")
        XCTAssertNotNil(pod.portalURL)
        XCTAssertNotNil(pod.caption)
    }

    func testValidationEtCacheLocalPhotoPOD() {
        // Rejette une image minuscule (pixel / icône 24x24)
        let tinyRenderer = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24))
        let tinyData = tinyRenderer.pngData { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }
        XCTAssertFalse(PreuveDepotStorage.estPhotoLivraisonValide(tinyData), "Une icône 24x24 doit être rejetée")

        // Accepte et met en cache hors-ligne une photo de livraison valide (420x320)
        let photoRenderer = UIGraphicsImageRenderer(size: CGSize(width: 420, height: 320))
        let photoData = photoRenderer.jpegData(withCompressionQuality: 0.85) { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 420, height: 320))
        }
        XCTAssertTrue(PreuveDepotStorage.estPhotoLivraisonValide(photoData))

        let testId = UUID()
        let nomFichier = PreuveDepotStorage.sauvegarderPhotoTransporteur(data: photoData, colisId: testId)
        XCTAssertNotNil(nomFichier)
        XCTAssertTrue(PreuveDepotStorage.existe(nomFichier: nomFichier))
        XCTAssertNotNil(PreuveDepotStorage.charger(nomFichier: nomFichier))
        PreuveDepotStorage.supprimer(nomFichier: nomFichier)
        XCTAssertFalse(PreuveDepotStorage.existe(nomFichier: nomFichier))
    }

    func testRetrocompatibilitePODEtConfidentialiteWidgets() throws {
        let pod = PreuvePhotoTransporteur(
            fichierLocal: "pod_secret_123.jpg",
            urlDistante: "https://cdn.chronopost.fr/pod/secret.jpg",
            urlPortailOfficiel: "https://www.chronopost.fr/tracking",
            source: "Chronopost",
            dateCapture: Date(),
            legende: "Déposé en boîte aux lettres"
        )
        let colis = Colis(
            numeroSuivi: "XY123456789FR",
            nom: "Casque Studio",
            marchand: "Apple",
            transporteurId: "chronopost",
            statut: .delivered,
            progression: 1.0,
            lieuActuel: "Paris 11e",
            etapes: [],
            photoTransporteur: pod
        )

        // Aller-retour sauvegarde portable v2 préserve photoTransporteur
        let backupData = try CloudSyncService.creerSauvegardePortable(colis: [colis], tombstones: [:], inclurePreuves: false)
        let decoded = try CloudSyncService.decoderSauvegardePortable(backupData)
        XCTAssertEqual(decoded.parcels.first?.photoTransporteur?.fichierLocal, "pod_secret_123.jpg")
        XCTAssertEqual(decoded.parcels.first?.photoTransporteur?.source, "Chronopost")
        XCTAssertEqual(decoded.parcels.first?.typePreuveAffiche, .photoTransporteur)

        // Confidentialité absolue : WidgetSnapshot ne doit jamais exposer d'URL ou de fichier photo de livraison
        let widgetItem = WidgetColisItem(
            id: colis.id.uuidString,
            nom: colis.nom,
            transporteur: colis.transporteur.nom,
            symbole: colis.transporteur.symbole,
            statutRaw: colis.statut.rawValue,
            statutLibelle: colis.statut.libelle,
            progression: colis.progression,
            lieu: colis.lieuActuel,
            eta: colis.etaTexte ?? "Livré"
        )
        let snap = WidgetSnapshot(misAJour: Date(), nbActifs: 0, nbEnLivraison: 0, nbLivres: 1, items: [widgetItem])
        let snapJSON = String(data: try JSONEncoder().encode(snap), encoding: .utf8) ?? ""
        XCTAssertFalse(snapJSON.contains("pod_secret_123.jpg"), "Aucune photo POD ne doit fuiter dans WidgetSnapshot")
        XCTAssertFalse(snapJSON.contains("cdn.chronopost.fr/pod"), "Aucune URL POD ne doit fuiter dans WidgetSnapshot")
        XCTAssertFalse(snapJSON.lowercased().contains("photo"), "Aucun champ photo ne doit exister dans WidgetSnapshot")
    }

    // MARK: - 9. Connexion Gmail directe (IMAPS), MIME/RFC822, Deep Link & préservation Keychain

    func testCompatibiliteStricteClesKeychainPreservees() {
        // Service Keychain identique pour préserver 100 % des tokens déjà enregistrés par l'utilisateur
        XCTAssertEqual(KeychainHelper.service, "com.rayanslm.kargo")

        // Toutes les clés existantes doivent garder strictement leur rawValue historique
        XCTAssertEqual(KeychainHelper.Compte.bearerToken.rawValue, "kargo_bearer_token_v1")
        XCTAssertEqual(KeychainHelper.Compte.laposteApiKey.rawValue, "kargo_laposte_api_key_v1")
        XCTAssertEqual(KeychainHelper.Compte.track17ApiKey.rawValue, "kargo_track17_api_key_v1")
        XCTAssertEqual(KeychainHelper.Compte.geminiApiKey.rawValue, "kargo_gemini_api_key_v1")
        XCTAssertEqual(KeychainHelper.Compte.gmailOAuthClientId.rawValue, "kargo_gmail_oauth_client_id_v1")
        XCTAssertEqual(KeychainHelper.Compte.gmailAccessToken.rawValue, "kargo_gmail_access_token_v1")
        XCTAssertEqual(KeychainHelper.Compte.gmailRefreshToken.rawValue, "kargo_gmail_refresh_token_v1")
        XCTAssertEqual(KeychainHelper.Compte.gmailTokenExpiry.rawValue, "kargo_gmail_token_expiry_v1")
        XCTAssertEqual(KeychainHelper.Compte.gmailEmail.rawValue, "kargo_gmail_email_v1")

        // Les nouvelles clés IMAP sont strictement additives et distinctes
        XCTAssertEqual(KeychainHelper.Compte.gmailIMAPEmail.rawValue, "kargo_gmail_imap_email_v1")
        XCTAssertEqual(KeychainHelper.Compte.gmailIMAPAppPassword.rawValue, "kargo_gmail_imap_app_password_v1")
        let allRaw: Set<String> = [
            KeychainHelper.Compte.bearerToken.rawValue,
            KeychainHelper.Compte.laposteApiKey.rawValue,
            KeychainHelper.Compte.track17ApiKey.rawValue,
            KeychainHelper.Compte.geminiApiKey.rawValue,
            KeychainHelper.Compte.gmailOAuthClientId.rawValue,
            KeychainHelper.Compte.gmailAccessToken.rawValue,
            KeychainHelper.Compte.gmailRefreshToken.rawValue,
            KeychainHelper.Compte.gmailTokenExpiry.rawValue,
            KeychainHelper.Compte.gmailEmail.rawValue,
            KeychainHelper.Compte.gmailIMAPEmail.rawValue,
            KeychainHelper.Compte.gmailIMAPAppPassword.rawValue,
        ]
        XCTAssertEqual(allRaw.count, 11, "Aucune collision de clé Keychain ne doit exister")
    }

    func testNormalisationEtValidationIdentifiantsIMAP() throws {
        let creds = try GmailIMAPService.validerIdentifiants(
            email: "  Rayan.Test@Gmail.COM ",
            appPassword: "abcd efgh ijkl mnop"
        )
        XCTAssertEqual(creds.email, "rayan.test@gmail.com")
        XCTAssertEqual(creds.password, "abcdefghijklmnop")

        XCTAssertThrowsError(try GmailIMAPService.validerIdentifiants(email: "pas-un-email", appPassword: "abcdefghijklmnop"))
        XCTAssertThrowsError(try GmailIMAPService.validerIdentifiants(email: "user@gmail.com", appPassword: "123"))

        // Échappement IMAP sûr (empêche l'injection de guillemets ou CRLF)
        XCTAssertEqual(GmailIMAPService.echapperChaineIMAP("ab\"cd\\ef\r\n"), "\"ab\\\"cd\\\\ef\"")

        // Parsing des réponses IMAP SEARCH et LIST \All
        let uids = GmailIMAPService.extraireUIDsRecherche(depuis: ["* SEARCH 101 105 204", "* SEARCH 310"])
        XCTAssertEqual(uids, [101, 105, 204, 310])
        let allBox = GmailIMAPService.extraireBoiteAllMail(depuis: [
            "* LIST (\\HasNoChildren) \"/\" \"INBOX\"",
            "* LIST (\\HasNoChildren \\All) \"/\" \"[Gmail]/Tous les messages\"",
        ])
        XCTAssertEqual(allBox, "[Gmail]/Tous les messages")

        // Les messages reportés au-delà du budget de scan restent prioritaires au cycle suivant.
        let pendingPlan = GmailIMAPService.repartirUIDsRecherche(
            recherche: Array(101...240),
            enAttente: Array(1...100),
            limite: 80
        )
        XCTAssertEqual(pendingPlan.aTraiter, Array((21...100).reversed()))
        XCTAssertEqual(pendingPlan.aReporter.count, 160)
        XCTAssertTrue(pendingPlan.aReporter.contains(1))
        XCTAssertEqual(
            GmailIMAPService.extraireUIDValidity(depuis: ["* OK [UIDVALIDITY 987654] UIDs valid"]),
            987654
        )

        XCTAssertNoThrow(try GmailIMAPService.extraireUIDsRechercheBorne(depuis: ["* SEARCH 1 2 3"]))
        XCTAssertEqual(try GmailIMAPService.extraireUIDsRechercheBorne(depuis: ["* SEARCH"]), [])
        XCTAssertThrowsError(try GmailIMAPService.extraireUIDsRechercheBorne(depuis: []))
        XCTAssertThrowsError(try GmailIMAPService.extraireUIDsRechercheBorne(depuis: ["* SEARCH 1 nope 3"]))
        XCTAssertThrowsError(try GmailIMAPService.extraireUIDsRechercheBorne(depuis: ["* SEARCH 1 2 1"]))
        let tropUIDs = (1...10_001).map(String.init).joined(separator: " ")
        XCTAssertThrowsError(try GmailIMAPService.extraireUIDsRechercheBorne(depuis: ["* SEARCH \(tropUIDs)"]))

        XCTAssertFalse(GmailIMAPService.tailleMessageIMAPValide(nil))
        XCTAssertFalse(GmailIMAPService.tailleMessageIMAPValide(0))
        XCTAssertFalse(GmailIMAPService.tailleMessageIMAPValide(12_000_001))
        XCTAssertTrue(GmailIMAPService.tailleMessageIMAPValide(12_000_000))

        let enteteComplete = Data("From: shop@example.com\r\nSubject: Colis\r\n\r\n".utf8)
        XCTAssertTrue(GmailIMAPService.enTeteIMAPComplete(enteteComplete))
        XCTAssertFalse(GmailIMAPService.enTeteIMAPComplete(Data(repeating: 65, count: 65_536)))
        XCTAssertFalse(GmailIMAPService.enTeteIMAPComplete(Data()))
        XCTAssertTrue(GmailIMAPService.corpsIMAPComplet(Data(repeating: 65, count: 100), tailleAttendue: 100))
        XCTAssertFalse(GmailIMAPService.corpsIMAPComplet(Data(repeating: 65, count: 99), tailleAttendue: 100))
        XCTAssertFalse(GmailIMAPService.corpsIMAPComplet(Data(repeating: 65, count: 100), tailleAttendue: 12_000_001))

        // Format de date RFC 3501
        var comps = DateComponents()
        comps.year = 2026; comps.month = 11; comps.day = 5
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        let date = Calendar(identifier: .gregorian).date(from: comps)!
        XCTAssertEqual(GmailIMAPService.construireDateIMAP(depuis: date), "05-Nov-2026")
    }

    func testDecodageMIMECompletRFC822AvecPhotoPOD() {
        // Génère un petit logo 24x24 (à filtrer) et une vraie photo POD 420x320 (à retenir)
        let logoData = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).pngData { ctx in
            UIColor.orange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }
        let podData = UIGraphicsImageRenderer(size: CGSize(width: 420, height: 320)).jpegData(withCompressionQuality: 0.85) { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 420, height: 320))
        }

        let htmlBody = "<html><body><p>Votre colis Chronopost XY123456789FR a été livré devant votre porte. Code de retrait : 482910.</p></body></html>"
        let htmlBase64 = Data(htmlBody.utf8).base64EncodedString()

        let rawRFC822 = [
            "From: Chronopost <notifications@chronopost.fr>",
            "Subject: =?UTF-8?Q?Votre_colis_Chronopost_a_=C3=A9t=C3=A9_livr=C3=A9?=",
            "Date: Fri, 25 Dec 2026 10:15:00 +0100",
            "MIME-Version: 1.0",
            "Content-Type: multipart/mixed; boundary=\"OUTER_BOUND\"",
            "",
            "--OUTER_BOUND",
            "Content-Type: multipart/alternative; boundary=\"INNER_BOUND\"",
            "",
            "--INNER_BOUND",
            "Content-Type: text/plain; charset=\"utf-8\"",
            "Content-Transfer-Encoding: quoted-printable",
            "",
            "Bonjour, votre colis Chronopost XY123456789FR a =C3=A9t=C3=A9 livr=C3=A9 devant la porte.",
            "Code de retrait : 482910",
            "--INNER_BOUND",
            "Content-Type: text/html; charset=\"utf-8\"",
            "Content-Transfer-Encoding: base64",
            "",
            htmlBase64,
            "--INNER_BOUND--",
            "--OUTER_BOUND",
            "Content-Type: image/png; name=\"logo_chronopost.png\"",
            "Content-Disposition: inline; filename=\"logo_chronopost.png\"",
            "Content-Transfer-Encoding: base64",
            "",
            logoData.base64EncodedString(),
            "--OUTER_BOUND",
            "Content-Type: image/jpeg; name=\"proof_of_delivery.jpg\"",
            "Content-Disposition: attachment; filename=\"proof_of_delivery.jpg\"",
            "Content-Transfer-Encoding: base64",
            "",
            podData.base64EncodedString(),
            "--OUTER_BOUND--",
            ""
        ].joined(separator: "\r\n")

        let parsed = RFC822MIMEParser.parseMessage(Data(rawRFC822.utf8))
        XCTAssertEqual(parsed.subject, "Votre colis Chronopost a été livré")
        XCTAssertTrue(parsed.plainText.contains("a été livré"))
        XCTAssertEqual(parsed.imageAttachments.count, 2)

        let parcels = GmailIMAPService.parserMessageRFC822(Data(rawRFC822.utf8))
        XCTAssertEqual(parcels.count, 1)
        let dto = parcels[0]
        XCTAssertEqual(dto.tracking_number, "XY123456789FR")
        XCTAssertEqual(dto.carrier, "chronopost")
        XCTAssertEqual(dto.pickup_code, "482910")
        XCTAssertNotNil(dto.pod_photo_data_base64, "La photo POD 420x320 doit être extraite en filtrant le logo 24x24")
        if let b64 = dto.pod_photo_data_base64, let imgData = Data(base64Encoded: b64) {
            XCTAssertTrue(PreuveDepotStorage.estPhotoLivraisonValide(imgData))
        }
    }

    func testDeepLinkImportEmailURL() throws {
        var comps = URLComponents(string: "kargo://import-email")!
        comps.queryItems = [
            URLQueryItem(name: "sender", value: "Colissimo <suivi@laposte.fr>"),
            URLQueryItem(name: "subject", value: "Votre colis Colissimo est disponible en point relais"),
            URLQueryItem(name: "body", value: "Numéro de suivi : 6A12345678901. Code de retrait : 739204. Point relais : Tabac Presse Bastille."),
        ]
        let url = try XCTUnwrap(comps.url)
        let res = GmailEmailParser.parseImportEmailURL(url)
        XCTAssertEqual(res.count, 1)
        XCTAssertEqual(res[0].tracking_number, "6A12345678901")
        XCTAssertEqual(res[0].carrier, "colissimo")
        XCTAssertEqual(res[0].pickup_code, "739204")

        // Un bulletin d'horaires d'un bureau La Poste ne doit jamais devenir un colis,
        // même si la page officielle contient un identifiant numérique nommé `code`.
        var horaires = URLComponents(string: "kargo://import-email")!
        horaires.queryItems = [
            URLQueryItem(name: "sender", value: "La Poste <notifications@laposte.fr>"),
            URLQueryItem(name: "subject", value: "Votre bureau de La Poste adapte ses horaires"),
            URLQueryItem(name: "body", value: "Retrouvez les horaires de votre bureau. Ouverture de 09h00 à 12h00 et de 14h00 à 17h00. Adresse : 57100."),
            URLQueryItem(name: "html", value: "<a href=\"https://www.laposte.fr/bureaux-de-poste/57100?code=57100001\">Voir les horaires</a>")
        ]
        XCTAssertTrue(GmailEmailParser.parseImportEmailURL(try XCTUnwrap(horaires.url)).isEmpty)

        var changementHoraires = URLComponents(string: "kargo://import-email")!
        changementHoraires.queryItems = [
            URLQueryItem(name: "sender", value: "La Poste <notifications@laposte.fr>"),
            URLQueryItem(name: "subject", value: "Changement des horaires de votre bureau de poste"),
            URLQueryItem(name: "body", value: "Les horaires de votre bureau sont modifiés. Identifiant établissement : 6A12345678901."),
            URLQueryItem(name: "html", value: "<a href=\"https://www.laposte.fr/bureaux-de-poste/givet?code=6A12345678901\">Voir les horaires</a>")
        ]
        XCTAssertTrue(GmailEmailParser.parseImportEmailURL(try XCTUnwrap(changementHoraires.url)).isEmpty)

        // Un vrai lien de suivi La Poste avec un code Colissimo reconnu reste importable.
        var suiviLaPoste = URLComponents(string: "kargo://import-email")!
        suiviLaPoste.queryItems = [
            URLQueryItem(name: "sender", value: "La Poste <suivi@laposte.fr>"),
            URLQueryItem(name: "subject", value: "Suivi de votre envoi"),
            URLQueryItem(name: "body", value: "Consultez les étapes de votre envoi."),
            URLQueryItem(name: "html", value: "<a href=\"https://www.laposte.fr/outils/suivre-vos-envois?code=6A12345678902\">Suivre mon colis</a>")
        ]
        let suiviRes = GmailEmailParser.parseImportEmailURL(try XCTUnwrap(suiviLaPoste.url))
        XCTAssertEqual(suiviRes.first?.tracking_number, "6A12345678902")

        // Fallback presse-papiers quand kargo://import-email est appelé sans paramètres
        let bareURL = URL(string: "kargo://import-email")!
        let clipboard = "Objet : Expédition UPS\nNuméro de suivi : 1Z999AA10123456784"
        let fallbackRes = GmailEmailParser.parseImportEmailURL(bareURL, fallbackText: clipboard)
        XCTAssertEqual(fallbackRes.count, 1)
        XCTAssertEqual(fallbackRes[0].tracking_number, "1Z999AA10123456784")
        XCTAssertEqual(fallbackRes[0].carrier, "ups")

        // URL d'un autre host ignorée
        let otherURL = URL(string: "kargo://colis/11111111-1111-1111-1111-111111111111")!
        XCTAssertTrue(GmailEmailParser.parseImportEmailURL(otherURL, fallbackText: clipboard).isEmpty)
    }

    func testGeometrieEtAnimationFondueTrajetHero() throws {
        let roissy = CLLocationCoordinate2D(latitude: 49.0097, longitude: 2.5479)
        let scanLocalProche = CLLocationCoordinate2D(latitude: 49.2, longitude: 2.55)
        let scanLocalSuivant = CLLocationCoordinate2D(latitude: 49.4, longitude: 2.6)

        let colisDemo = try XCTUnwrap(Colis.exemplesDemo().first)
        let segmentLocal = KargoHeroRouteGeometry.pointsParcours(pour: colisDemo)
        XCTAssertEqual(segmentLocal.count, 1, "Le rayon local de 90 km exclut le scan de Liège sans inventer un trajet entre scans éloignés.")
        XCTAssertEqual(try XCTUnwrap(segmentLocal.first).latitude, roissy.latitude, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(segmentLocal.last).longitude, roissy.longitude, accuracy: 0.01)

        let courbe = KargoHeroRouteGeometry.interpolerCourbe(
            points: [roissy, scanLocalProche, scanLocalSuivant],
            echantillonsParSegment: 16
        )
        XCTAssertEqual(courbe.count, 33)
        XCTAssertEqual(try XCTUnwrap(courbe.first).latitude, roissy.latitude, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(courbe.last).longitude, scanLocalSuivant.longitude, accuracy: 0.0001)
        let capEst = KargoHeroRouteGeometry.angle(sur: [
            CLLocationCoordinate2D(latitude: 0, longitude: 0),
            CLLocationCoordinate2D(latitude: 0, longitude: 1)
        ], a: 0.5)
        XCTAssertEqual(capEst, .pi / 2, accuracy: 0.001, "Le colis doit s'orienter dans le sens du trajet")

        let miTrajet = KargoHeroRouteGeometry.tranche(courbe: courbe, de: 0.0, a: 0.5)
        XCTAssertGreaterThanOrEqual(miTrajet.count, 2)
        let queue = KargoHeroRouteGeometry.tranche(courbe: courbe, de: 0.25, a: 0.65)
        XCTAssertGreaterThanOrEqual(queue.count, 2)
        XCTAssertTrue(KargoHeroRouteGeometry.tranche(courbe: courbe, de: 0.5, a: 0.5).isEmpty)

        XCTAssertFalse(KargoHeroRouteGeometry.animationAutorisee(
            estSelectionnee: true, sceneActive: true, reduceMotion: false,
            estUITest: false, nombrePoints: 1
        ), "Un seul point confirmé reste statique.")
        XCTAssertTrue(KargoHeroRouteGeometry.animationAutorisee(
            estSelectionnee: true, sceneActive: true, reduceMotion: false,
            estUITest: false, nombrePoints: 2
        ), "Deux coordonnées connues suffisent pour animer leur segment.")
        XCTAssertFalse(KargoHeroRouteGeometry.animationAutorisee(
            estSelectionnee: true, sceneActive: true, reduceMotion: false,
            estUITest: false, nombrePoints: 0
        ))
        XCTAssertFalse(KargoHeroRouteGeometry.animationAutorisee(
            estSelectionnee: true, sceneActive: true, reduceMotion: true,
            estUITest: false, nombrePoints: 2
        ))

        let gpsLivreur = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        let colisProche = CLLocationCoordinate2D(latitude: 48.8568, longitude: 2.3522)
        let relaisProche = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3524)
        XCTAssertNil(KargoHeroRouteGeometry.positionLivreurDistincte(
            gps: gpsLivreur,
            procheDe: [colisProche, nil]
        ), "Le repère livreur ne doit pas doubler celui du colis.")
        XCTAssertNil(KargoHeroRouteGeometry.positionLivreurDistincte(
            gps: gpsLivreur,
            procheDe: [nil, relaisProche]
        ), "Le repère livreur ne doit pas se superposer au relais.")
        let livreurDistinct = try XCTUnwrap(KargoHeroRouteGeometry.positionLivreurDistincte(
            gps: gpsLivreur,
            procheDe: [roissy]
        ))
        XCTAssertEqual(livreurDistinct.latitude, gpsLivreur.latitude, accuracy: 0.0001)
        XCTAssertEqual(livreurDistinct.longitude, gpsLivreur.longitude, accuracy: 0.0001)

        // Le Hero boucle en continu sur un cycle ralenti de 18 s.
        let dureeCycle: TimeInterval = 18.0
        let debut = KargoHeroRouteGeometry.etatAnimationFondue(temps: 0.0, dureeCycle: dureeCycle)
        XCTAssertEqual(debut.opaciteGlobale, 0.0, accuracy: 0.001)
        XCTAssertEqual(debut.progression, 0.0, accuracy: 0.001)

        let milieu = KargoHeroRouteGeometry.etatAnimationFondue(temps: 8.0, dureeCycle: dureeCycle)
        XCTAssertGreaterThan(milieu.opaciteGlobale, 0.95)
        XCTAssertGreaterThan(milieu.progression, 0.4)
        XCTAssertLessThan(milieu.progression, 0.85)

        let arrivee = KargoHeroRouteGeometry.etatAnimationFondue(temps: 16.4, dureeCycle: dureeCycle)
        XCTAssertEqual(arrivee.progression, 1.0, accuracy: 0.001)
        XCTAssertGreaterThan(arrivee.pulseArrivee, 0.5)

        let fin = KargoHeroRouteGeometry.etatAnimationFondue(temps: 17.99, dureeCycle: dureeCycle)
        XCTAssertEqual(fin.opaciteGlobale, 0.0, accuracy: 0.001)
        let cycleSuivant = KargoHeroRouteGeometry.etatAnimationFondue(temps: 18.25, dureeCycle: dureeCycle)
        let memePhase = KargoHeroRouteGeometry.etatAnimationFondue(temps: 0.25, dureeCycle: dureeCycle)
        XCTAssertEqual(cycleSuivant.progression, memePhase.progression, accuracy: 0.0001)
        XCTAssertEqual(cycleSuivant.opaciteGlobale, memePhase.opaciteGlobale, accuracy: 0.0001)
    }

    // MARK: - 10. Livraison du jour, Live Activity carte & extraction auto du nom produit

    func testDetectionLivraisonPourLaJournee() {
        let now = Date()
        let demain = Calendar.current.date(byAdding: .day, value: 1, to: now)!

        let enLivraison = Colis(
            numeroSuivi: "6A11111111111",
            nom: "Écouteurs",
            marchand: "Amazon",
            transporteurId: "colissimo",
            statut: .outForDelivery,
            progression: 0.85,
            lieuActuel: "Paris",
            etapes: []
        )
        XCTAssertTrue(enLivraison.estLivraisonAujourdhui(maintenant: now))

        let prevuAujourdhui = Colis(
            numeroSuivi: "6A22222222222",
            nom: "Veste",
            marchand: "Nike",
            transporteurId: "colissimo",
            statut: .inTransit,
            progression: 0.72,
            lieuActuel: "Hub Paris",
            etapes: [],
            dateLivraisonEstimee: now
        )
        XCTAssertTrue(prevuAujourdhui.estLivraisonAujourdhui(maintenant: now))

        let prevuDemain = Colis(
            numeroSuivi: "6A33333333333",
            nom: "Livre",
            marchand: "Fnac",
            transporteurId: "colissimo",
            statut: .inTransit,
            progression: 0.50,
            lieuActuel: "Lyon",
            etapes: [],
            dateLivraisonEstimee: demain
        )
        XCTAssertFalse(prevuDemain.estLivraisonAujourdhui(maintenant: now))

        let dejaLivre = Colis(
            numeroSuivi: "6A44444444444",
            nom: "Montre",
            marchand: "Apple",
            transporteurId: "chronopost",
            statut: .delivered,
            progression: 1.0,
            lieuActuel: "Paris",
            etapes: [],
            dateLivraisonEstimee: now
        )
        XCTAssertFalse(dejaLivre.estLivraisonAujourdhui(maintenant: now))
    }

    func testExtractionNomProduitDepuisEmails() {
        // 1. JSON-LD schema.org Order
        let htmlJsonLD = """
        <html><head>
        <script type="application/ld+json">
        {"@context":"http://schema.org","@type":"Order","acceptedOffer":{"@type":"Offer","itemOffered":{"@type":"Product","name":"Apple AirPods Pro 3 USB-C"}}}
        </script>
        </head><body><p>Votre colis Chronopost XY987654321FR est en route.</p></body></html>
        """
        let resJsonLD = GmailEmailParser.parseMessage(
            sender: "Apple Store <orders@apple.com>",
            subject: "Votre commande est en route",
            bodyText: "Votre colis Chronopost XY987654321FR est en route.",
            htmlBody: htmlJsonLD
        )
        XCTAssertEqual(resJsonLD.count, 1)
        XCTAssertEqual(resJsonLD[0].title, "Apple AirPods Pro 3 USB-C")

        // 2. Motif marchand dans le corps (Article : ...)
        let resFnac = GmailEmailParser.parseMessage(
            sender: "Fnac <commandes@fnac.com>",
            subject: "Confirmation d'expédition de votre commande Fnac",
            bodyText: "Bonjour,\nArticle : Clavier mécanique Keychron K2 Pro\nNuméro de suivi : 6A55566677788\nBonne réception.",
            htmlBody: ""
        )
        XCTAssertEqual(resFnac.count, 1)
        XCTAssertEqual(resFnac[0].title, "Clavier mécanique Keychron K2 Pro")

        // Les notifications Colissimo / La Poste doivent être importées comme colis,
        // même si le marchand n'est pas précisé dans l'e-mail du transporteur.
        let resLaPoste = GmailEmailParser.parseMessage(
            sender: "La Poste <suivi@laposte.fr>",
            subject: "Votre Colissimo a été pris en charge",
            bodyText: "Votre colis a été pris en charge par La Poste. Numéro de suivi : 6A12345678901. Suivez votre envoi sur laposte.fr."
        )
        XCTAssertEqual(resLaPoste.count, 1)
        XCTAssertEqual(resLaPoste.first?.tracking_number, "6A12345678901")
        XCTAssertTrue(["colissimo", "laposte"].contains(resLaPoste.first?.carrier ?? ""))

        let resLaposteLien = GmailEmailParser.parseMessage(
            sender: "notifications@laposte.fr",
            subject: "Votre envoi est en route",
            bodyText: "Consultez le suivi de votre envoi.",
            htmlBody: "<a href=\"https://www.laposte.fr/outils/suivre-vos-envois?code=6A12345678902\">Suivre mon colis</a>"
        )
        XCTAssertEqual(resLaposteLien.count, 1)
        XCTAssertEqual(resLaposteLien.first?.tracking_number, "6A12345678902")

        // Une newsletter La Poste avec des liens de suivi génériques ne doit pas créer de colis.
        let resNewsletter = GmailEmailParser.parseMessage(
            sender: "La Poste <newsletter@info.laposte.fr>",
            subject: "Découvrez les nouveautés de La Poste",
            bodyText: "Nos idées cadeaux et nos offres du moment. Retrouvez tous nos services de livraison."
        )
        XCTAssertTrue(resNewsletter.isEmpty)

        // Les séparateurs CRLF des e-mails et le texte collé doivent aussi conserver
        // la limite de ligne, sans inclure le numéro de suivi dans le nom du produit.
        let texteColle = "De : Fnac <commandes@fnac.com>\r\nObjet : Votre colis est expédié\r\nBonjour,\r\nProduit : Casque Sony WH-1000XM6\r\nNuméro de suivi : 6A55566677788\r\nMerci."
        let resColle = GmailEmailParser.parsePastedText(texteColle)
        XCTAssertEqual(resColle.count, 1)
        XCTAssertEqual(resColle.first?.title, "Casque Sony WH-1000XM6")

        let fauxLibelle = GmailEmailParser.extractProductName(
            subject: "Confirmation d'expédition de votre commande Fnac",
            bodyText: "Veuillez consulter cet article : conditions générales de livraison.",
            merchant: "Fnac"
        )
        XCTAssertEqual(fauxLibelle, "Colis Fnac")

        // 3. Détection stricte des noms génériques vs vrais noms produits
        XCTAssertTrue(GmailEmailParser.estNomGenerique("Colis Colissimo", transporteur: "Colissimo", marchand: "Colissimo"))
        XCTAssertTrue(GmailEmailParser.estNomGenerique("Votre commande a été expédiée", transporteur: "DHL", marchand: "Amazon"))
        XCTAssertFalse(GmailEmailParser.estNomGenerique("Casque Sony WH-1000XM6", transporteur: "Colissimo", marchand: "Fnac"))
    }

    @MainActor
    func testEnrichissementGmailNeRemplaceJamaisNomPersonnalise() async {
        let store = KargoStore(pourTests: true)
        let codeGenerique = "6A70000000001"
        let codePerso = "6A70000000002"

        let cGenerique = Colis(
            numeroSuivi: codeGenerique,
            nom: "Colis Colissimo",
            marchand: "Colissimo",
            transporteurId: "colissimo",
            statut: .inTransit,
            progression: 0.4,
            lieuActuel: "Paris",
            etapes: []
        )
        let cPerso = Colis(
            numeroSuivi: codePerso,
            nom: "Cadeau Anniversaire",
            marchand: "Fnac",
            transporteurId: "colissimo",
            statut: .inTransit,
            progression: 0.4,
            lieuActuel: "Lyon",
            etapes: []
        )
        store.colis.append(contentsOf: [cGenerique, cPerso])
        defer {
            store.colis.removeAll { $0.id == cGenerique.id || $0.id == cPerso.id }
        }

        let dto1 = GmailParcelDTO(
            tracking_number: codeGenerique,
            carrier: "colissimo",
            carrier_name: "Colissimo",
            merchant: "Fnac",
            title: "Casque Sony WH-1000XM6",
            email_subject: "Votre commande Fnac",
            email_date: "2026-12-25T10:00:00Z",
            tracking_url: nil,
            pickup_code: nil,
            pickup_deadline: nil,
            pickup_location: nil,
            pickup_lat: nil,
            pickup_lon: nil
        )
        let dto2 = GmailParcelDTO(
            tracking_number: codePerso,
            carrier: "colissimo",
            carrier_name: "Colissimo",
            merchant: "Fnac",
            title: "Enceinte Bluetooth",
            email_subject: "Votre commande Fnac",
            email_date: "2026-12-25T10:00:00Z",
            tracking_url: nil,
            pickup_code: nil,
            pickup_deadline: nil,
            pickup_location: nil,
            pickup_lat: nil,
            pickup_lon: nil
        )

        let enrichis = await store.enrichirExistantsDepuisGmail([dto1, dto2])
        XCTAssertEqual(enrichis, 1, "Seul le colis au nom générique doit être renommé")
        XCTAssertEqual(store.colis.first(where: { $0.id == cGenerique.id })?.nom, "Casque Sony WH-1000XM6")
        XCTAssertEqual(store.colis.first(where: { $0.id == cPerso.id })?.nom, "Cadeau Anniversaire")
    }

    @MainActor
    func testLiveActivityContentStateRetrocompatibiliteEtTaillePayload() throws {
        let legacyJSON = """
        {
          "nom": "Casque Studio",
          "transporteurNom": "Chronopost",
          "symbole": "bolt.fill",
          "statutLibelle": "En cours de livraison",
          "statutRaw": "out_for_delivery",
          "lieuActuel": "Paris 11e",
          "etaTexte": "Aujourd'hui 14h-16h",
          "progression": 0.85,
          "codeRetrait": "482910",
          "derniereMaj": 760000000
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(KargoActivityAttributes.ContentState.self, from: legacyJSON)
        XCTAssertEqual(decoded.codeRetrait, "482910")
        var colisAvecCode = try XCTUnwrap(Colis.exemplesDemo().first)
        colisAvecCode.codeRetrait = "482910"
        XCTAssertEqual(
            LiveActivityManager.makeContentState(colisAvecCode).codeRetrait,
            "482910",
            "Le code de retrait doit traverser le modèle colis jusqu'au ContentState ActivityKit."
        )
        XCTAssertEqual(decoded.nom, "Casque Studio")
        XCTAssertEqual(decoded.statutRaw, "out_for_delivery")
        XCTAssertNil(decoded.carteFichier)
        XCTAssertNil(decoded.carteFichierDynamicIsland)
        XCTAssertFalse(decoded.estLivraisonAujourdhui)
        XCTAssertNil(decoded.arretsRestants)

        let enriched = KargoActivityAttributes.ContentState(
            nom: "Casque Studio",
            transporteurNom: "Chronopost",
            symbole: "bolt.fill",
            statutRaw: "out_for_delivery",
            statutLibelle: "En cours de livraison",
            progression: 0.85,
            lieuActuel: "Paris 11e",
            etaTexte: "Aujourd'hui 14h-16h",
            derniereMaj: Date(),
            codeRetrait: "482910",
            carteFichier: "11111111-1111-1111-1111-111111111111.jpg",
            carteFichierDynamicIsland: "11111111-1111-1111-1111-111111111111_di.jpg",
            carteVersion: 1766680000,
            estLivraisonAujourdhui: true,
            arretsRestants: 3
        )
        let encoded = try JSONEncoder().encode(enriched)
        XCTAssertLessThan(encoded.count, 1024, "Le payload ActivityKit doit rester très largement sous la limite de 4 Ko")
        XCTAssertEqual(KargoLiveActivityMapStore.nomFichier(pour: "abc-123", variante: .lockScreen), "abc-123.jpg")
        XCTAssertEqual(KargoLiveActivityMapStore.nomFichier(pour: "abc-123", variante: .dynamicIsland), "abc-123_di.jpg")
    }

    func testReglagesPartagesLiveActivityEtSyncGmailParDefaut() {
        let kLA = KargoReglagesPartages.liveActivityAutoJourKey
        let kGmail = KargoReglagesPartages.syncGmailAutoKey
        let prevLA = UserDefaults.standard.object(forKey: kLA)
        let prevGmail = UserDefaults.standard.object(forKey: kGmail)
        let appGroupDefaults = KargoReglagesPartages.defaultsAppGroup()
        let prevLAAppGroup = appGroupDefaults?.object(forKey: kLA)
        UserDefaults.standard.removeObject(forKey: kLA)
        UserDefaults.standard.removeObject(forKey: kGmail)
        appGroupDefaults?.removeObject(forKey: kLA)
        defer {
            if let prevLA { UserDefaults.standard.set(prevLA, forKey: kLA) } else { UserDefaults.standard.removeObject(forKey: kLA) }
            if let prevGmail { UserDefaults.standard.set(prevGmail, forKey: kGmail) } else { UserDefaults.standard.removeObject(forKey: kGmail) }
            if let prevLAAppGroup { appGroupDefaults?.set(prevLAAppGroup, forKey: kLA) } else { appGroupDefaults?.removeObject(forKey: kLA) }
        }
        XCTAssertTrue(KargoReglagesPartages.liveActivityAutoJourLivraison)
        XCTAssertTrue(KargoReglagesPartages.syncGmailAuto)
    }

    @MainActor
    func testLiveActivityAntiRaceGeneration() async {
        let manager = LiveActivityManager.shared
        let idA = "test-race-colis-a-\(UUID().uuidString)"
        let idB = "test-race-colis-b-\(UUID().uuidString)"

        let jetonInitial = manager.demarrerOperation(colisId: idA)
        XCTAssertTrue(manager.estOperationCourante(jetonInitial, verifierGlobale: true))

        // Simule un désépinglage/archivage concurrent pendant qu'un rendu MapKit est en attente d'await
        let tacheConcurrente = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(25))
            manager.invaliderOperation(colisId: idA)
        }
        try? await Task.sleep(for: .milliseconds(60))
        await tacheConcurrente.value

        XCTAssertFalse(
            manager.estOperationCourante(jetonInitial, verifierGlobale: false),
            "Un désépinglage concurrent doit invalider le jeton de l'opération en cours"
        )
        XCTAssertFalse(manager.estOperationCourante(jetonInitial, verifierGlobale: true))

        // Un nouvel épinglage sur un autre colis invalide le jeton global précédent
        let jetonA2 = manager.demarrerOperation(colisId: idA)
        let jetonB = manager.demarrerOperation(colisId: idB)
        XCTAssertFalse(manager.estOperationCourante(jetonA2, verifierGlobale: true))
        XCTAssertTrue(manager.estOperationCourante(jetonB, verifierGlobale: true))
    }

    func testAppGroupLiveActivityResoutSuffixeSideStorePourExtension() {
        let base = WidgetSnapshot.candidatsAppGroup(bundleIdentifier: "com.rayanslm.kargo")
        XCTAssertTrue(base.contains("group.com.rayanslm.kargo"))

        let appSignee = WidgetSnapshot.candidatsAppGroup(bundleIdentifier: "com.rayanslm.kargo.TEAM123")
        XCTAssertTrue(appSignee.contains("group.com.rayanslm.kargo.TEAM123"))

        let extensionSignee = WidgetSnapshot.candidatsAppGroup(bundleIdentifier: "com.rayanslm.kargo.widget.TEAM123")
        XCTAssertTrue(extensionSignee.contains("group.com.rayanslm.kargo.TEAM123"))
        XCTAssertFalse(extensionSignee.contains("group.com.rayanslm.kargo.widget.TEAM123"))
    }

    func testLiveActivityMapStoreQuotaEtEviction() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("kargo_map_quota_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let payload = Data(repeating: 0xFF, count: 64)
        for i in 0..<10 {
            _ = KargoLiveActivityMapStore.sauvegarder(data: payload, pour: "colis-\(i)", variante: .lockScreen, baseURL: tmp, quotaMax: 12)
            _ = KargoLiveActivityMapStore.sauvegarder(data: payload, pour: "colis-\(i)", variante: .dynamicIsland, baseURL: tmp, quotaMax: 12)
        }

        let dir = try XCTUnwrap(KargoLiveActivityMapStore.dossierCartes(baseURL: tmp))
        let restants = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        XCTAssertLessThanOrEqual(restants.count, 12, "Le quota App Group doit borner le nombre de captures stockées")
        let noms = Set(restants.map(\.lastPathComponent))
        XCTAssertTrue(noms.contains("colis-9.jpg"))
        XCTAssertTrue(noms.contains("colis-9_di.jpg"))
    }

    func testLiveActivityMapRendererBoundingBoxInclutPositionEtLivreur() throws {
        let etape1 = EtapeColis(date: Date().addingTimeInterval(-7200), titre: "Départ", detail: "Pris en charge", lieu: "Lyon", statut: .shipped, latitude: 45.7640, longitude: 4.8357)
        let etape2 = EtapeColis(date: Date().addingTimeInterval(-3600), titre: "Hub", detail: "En transit", lieu: "Dijon", statut: .inTransit, latitude: 47.3220, longitude: 5.0415)
        let colis = Colis(
            numeroSuivi: "6A90000000009",
            nom: "Écran Studio",
            marchand: "Apple",
            transporteurId: "chronopost",
            statut: .outForDelivery,
            progression: 0.9,
            lieuActuel: "Paris",
            latitude: 48.8566,
            longitude: 2.3522,
            etapes: [etape1, etape2],
            suiviLivreur: SuiviLivreur(
                latitude: 48.9200,
                longitude: 2.2800,
                arretsRestants: 2,
                creneau: "14h-16h"
            )
        )

        for variante in KargoLiveActivityMapStore.Variante.allCases {
            let region = try XCTUnwrap(LiveActivityMapRenderer.region(pour: colis, variante: variante))
            let minLat = region.center.latitude - region.span.latitudeDelta * 0.5
            let maxLat = region.center.latitude + region.span.latitudeDelta * 0.5
            let minLon = region.center.longitude - region.span.longitudeDelta * 0.5
            let maxLon = region.center.longitude + region.span.longitudeDelta * 0.5

            let cur = try XCTUnwrap(colis.coordonneeActuelle)
            let drv = try XCTUnwrap(colis.suiviLivreur?.coordonnee)
            XCTAssertGreaterThanOrEqual(cur.latitude, minLat)
            XCTAssertLessThanOrEqual(cur.latitude, maxLat)
            XCTAssertGreaterThanOrEqual(cur.longitude, minLon)
            XCTAssertLessThanOrEqual(cur.longitude, maxLon)
            XCTAssertGreaterThanOrEqual(drv.latitude, minLat)
            XCTAssertLessThanOrEqual(drv.latitude, maxLat)
            XCTAssertGreaterThanOrEqual(drv.longitude, minLon)
            XCTAssertLessThanOrEqual(drv.longitude, maxLon)
        }
    }

    func testLiveActivityBornageLabelsEtCompactTrailing() {
        let longState = KargoActivityAttributes.ContentState(
            nom: "Casque Studio Sans Fil Édition Limitée",
            transporteurNom: "Chronopost",
            symbole: "bolt.fill",
            statutRaw: StatutColis.outForDelivery.rawValue,
            statutLibelle: "En cours de livraison",
            progression: 0.85,
            lieuActuel: "Paris 11e",
            etaTexte: "Aujourd'hui entre 14h30 et 18h45 environ",
            derniereMaj: Date(),
            codeRetrait: "CODE-LONG-998877665544",
            estLivraisonAujourdhui: true,
            arretsRestants: nil
        )
        let badgePin = KargoLiveActivityFormatter.badgeCourt(pour: longState, pin: longState.codeRetrait, pct: 85)
        XCTAssertLessThanOrEqual(badgePin.count, 15, "Le badge de livraison doit rester borné contre le clipping")
        XCTAssertFalse(badgePin.hasPrefix("PIN "), "Le PIN est présenté une seule fois dans sa ligne dédiée.")

        let badgeEta = KargoLiveActivityFormatter.badgeCourt(pour: longState, pin: nil, pct: 85)
        XCTAssertEqual(badgePin, badgeEta, "Le badge supérieur doit privilégier l'ETA ; le code reste dans la ligne PIN.")
        XCTAssertLessThanOrEqual(badgeEta.count, 15, "Le badge ETA doit rester borné contre le clipping")

        let compact = KargoLiveActivityFormatter.compactTrailingText(pour: longState, pct: 85)
        XCTAssertLessThanOrEqual(compact.count, 7, "Le texte compact Dynamic Island ne doit jamais déborder")
        XCTAssertFalse(badgeEta.lowercased().contains("aujourd'hui"), "Le badge ETA ne doit pas répéter le libellé Aujourd'hui.")

        var sansETA = longState
        sansETA.codeRetrait = nil
        sansETA.etaTexte = ""
        sansETA.etaIA = nil
        sansETA.arretsRestants = nil
        sansETA.estLivraisonAujourdhui = false
        sansETA.statutRaw = StatutColis.inTransit.rawValue
        sansETA.statutLibelle = "En transit"
        let badgeSansETA = KargoLiveActivityFormatter.badgeCourt(pour: sansETA, pin: nil, pct: 85)
        XCTAssertEqual(badgeSansETA, "Suivi actif", "Le badge ne doit pas répéter le pourcentage déjà affiché à côté.")
        XCTAssertEqual(KargoLiveActivityFormatter.compactTrailingText(pour: sansETA, pct: 85), "Suivi", "Le mode compact ne doit pas afficher un pourcentage superflu.")

        sansETA.estLivraisonAujourdhui = true
        sansETA.statutRaw = StatutColis.outForDelivery.rawValue
        let badgeAujourdhui = KargoLiveActivityFormatter.badgeCourt(pour: sansETA, pin: nil, pct: 85)
        XCTAssertEqual(badgeAujourdhui, "Livraison", "Le badge doit différencier l'échéance du libellé Aujourd'hui.")
    }

    func testLiveActivityAutoriseTroisColisSimultanes() {
        XCTAssertTrue(LiveActivityManager.peutAjouterLiveActivity(nombreActives: 0))
        XCTAssertTrue(LiveActivityManager.peutAjouterLiveActivity(nombreActives: 1))
        XCTAssertTrue(LiveActivityManager.peutAjouterLiveActivity(nombreActives: 2))
        XCTAssertFalse(LiveActivityManager.peutAjouterLiveActivity(nombreActives: 3))
        XCTAssertFalse(LiveActivityManager.peutAjouterLiveActivity(nombreActives: 4))
        XCTAssertFalse(LiveActivityManager.peutAjouterLiveActivity(nombreActives: -1))
    }

    func testLiveActivityReserveLesPlacesPendantLesCreationsConcurrentes() {
        XCTAssertTrue(LiveActivityManager.peutAjouterLiveActivity(nombreActives: 1, nombreEnCreation: 1))
        XCTAssertFalse(LiveActivityManager.peutAjouterLiveActivity(nombreActives: 2, nombreEnCreation: 1))
        XCTAssertFalse(LiveActivityManager.peutAjouterLiveActivity(nombreActives: -1, nombreEnCreation: 0))
    }

    func testInterpolationCoordonneeAfficheeNeModifiePasLaSource() {
        let depart = CoordonneesColisAffichees(CLLocationCoordinate2D(latitude: 48.0, longitude: 2.0))
        let cible = CoordonneesColisAffichees(CLLocationCoordinate2D(latitude: 46.0, longitude: 4.0))
        let milieu = depart.interpoler(vers: cible, fraction: 0.5)
        XCTAssertEqual(milieu.latitude, 47.0, accuracy: 0.0001)
        XCTAssertEqual(milieu.longitude, 3.0, accuracy: 0.0001)
        XCTAssertEqual(depart.latitude, 48.0, accuracy: 0.0001)
    }

    @MainActor
    func testDetectionExtensionWidgetNeConfondPasAvecShareExtension() {
        let share = URL(fileURLWithPath: "/tmp/KargoShareExtension.appex")
        let widget = URL(fileURLWithPath: "/tmp/KargoWidget.appex")
        let autre = URL(fileURLWithPath: "/tmp/AutreExtension.appex")

        XCTAssertFalse(LiveActivityManager.contientExtensionWidget([share, autre]))
        XCTAssertTrue(LiveActivityManager.contientExtensionWidget([share, widget]))
        XCTAssertFalse(LiveActivityManager.contientExtensionWidget([]))
    }
    func testWatchPayloadRetraitEtRetrocompatibilite() throws {
        let ancienJSON = """
        {
          "updatedAt": 0,
          "activeCount": 1,
          "deliveredCount": 0,
          "parcels": [{
            "id": "legacy",
            "name": "Ancien colis",
            "carrier": "La Poste",
            "status": "inTransit",
            "statusLabel": "En transit",
            "progress": 0.4,
            "location": "Paris",
            "eta": "Demain"
          }]
        }
        """.data(using: .utf8)!
        let legacy = try JSONDecoder().decode(KargoWatchPayload.self, from: ancienJSON)
        XCTAssertNil(legacy.parcels.first?.pickupCode)
        XCTAssertNil(legacy.parcels.first?.pickupMode)

        let parcel = KargoWatchParcel(
            id: "pickup",
            name: "Colis relais",
            carrier: "Chronopost",
            status: "readyForPickup",
            statusLabel: "À retirer",
            progress: 1,
            location: "Paris",
            eta: "Avant 19h",
            pickupCode: "482910",
            pickupMode: "Point relais"
        )
        let encoded = try JSONEncoder().encode(parcel)
        let decoded = try JSONDecoder().decode(KargoWatchParcel.self, from: encoded)
        XCTAssertEqual(decoded.pickupCode, "482910")
        XCTAssertEqual(decoded.pickupMode, "Point relais")
    }

}
