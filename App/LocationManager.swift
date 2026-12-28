import Foundation
import CoreLocation
import MapKit
import UserNotifications
import Observation

enum ModeTrajet: String, CaseIterable {
    case pied
    case voiture

    var libelle: String {
        switch self {
        case .pied: return "À pied"
        case .voiture: return "En voiture"
        }
    }

    var symbole: String {
        switch self {
        case .pied: return "figure.walk"
        case .voiture: return "car.fill"
        }
    }

    var launchOption: String {
        switch self {
        case .pied: return MKLaunchOptionsDirectionsModeWalking
        case .voiture: return MKLaunchOptionsDirectionsModeDriving
        }
    }
}

struct TrajetEstimation: Hashable {
    let distanceMetres: CLLocationDistance
    let dureePiedSecondes: TimeInterval?
    let dureeVoitureSecondes: TimeInterval?
    let calculeLe: Date

    var distanceTexte: String {
        Self.formaterDistance(distanceMetres)
    }

    var resumeComplet: String {
        var morceaux: [String] = [distanceTexte]
        if let pied = dureePiedSecondes {
            morceaux.append("\(Self.formaterDuree(pied)) à pied")
        }
        if let voiture = dureeVoitureSecondes {
            morceaux.append("\(Self.formaterDuree(voiture)) en voiture")
        }
        return morceaux.joined(separator: " · ")
    }

    static func formaterDistance(_ metres: CLLocationDistance) -> String {
        if metres < 1000 {
            let arrondi = max(10, Int((metres / 10).rounded()) * 10)
            return "\(arrondi) m"
        }
        let km = metres / 1000.0
        let fmt = NumberFormatter()
        fmt.locale = Locale(identifier: "fr_FR")
        fmt.numberStyle = .decimal
        fmt.minimumFractionDigits = km < 10 ? 1 : 0
        fmt.maximumFractionDigits = km < 10 ? 1 : 0
        let texte = fmt.string(from: NSNumber(value: km)) ?? String(format: "%.1f", km)
        return "\(texte) km"
    }

    static func formaterDuree(_ secondes: TimeInterval) -> String {
        let totalMinutes = max(1, Int((secondes / 60.0).rounded()))
        if totalMinutes < 60 {
            return "\(totalMinutes) min"
        }
        let heures = totalMinutes / 60
        let minutes = totalMinutes % 60
        if minutes == 0 {
            return "\(heures) h"
        }
        return String(format: "%d h %02d", heures, minutes)
    }
}

@Observable
@MainActor
final class KargoLocationManager: NSObject, CLLocationManagerDelegate {
    static let shared = KargoLocationManager()

    var dernierePosition: CLLocation?
    var autorisation: CLAuthorizationStatus
    var enLocalisation = false
    var erreurMessage: String?

    private let manager = CLLocationManager()
    private var cacheETA: [String: (estimation: TrajetEstimation, origine: CLLocation)] = [:]
    private var calculsEnCours: Set<String> = []
    private var demandeEnAttente = false

    override init() {
        self.autorisation = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var estAutorise: Bool {
        autorisation == .authorizedWhenInUse || autorisation == .authorizedAlways
    }

    var estRefuse: Bool {
        autorisation == .denied || autorisation == .restricted
    }

    func configurerRappelsProximite(colis: [Colis], actif: Bool) -> String {
        let prefixe = "kargo-relay-"
        for region in manager.monitoredRegions where region.identifier.hasPrefix(prefixe) {
            manager.stopMonitoring(for: region)
        }
        guard actif else { return "Rappels de proximité désactivés." }
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else {
            return "Les rappels de proximité ne sont pas disponibles sur cet appareil."
        }
        guard manager.authorizationStatus == .authorizedAlways else {
            manager.requestAlwaysAuthorization()
            return "Autorise la position « Toujours » dans iOS pour recevoir un rappel à l’approche d’un relais. Kargo utilise des zones géographiques, pas un suivi GPS continu."
        }
        let rayonMax = manager.maximumRegionMonitoringDistance
        guard rayonMax > 0 else { return "Le suivi des zones géographiques est indisponible." }
        var ajoutes = 0
        for colisActif in colis where colisActif.estDisponibleRetrait && !colisActif.archive {
            guard let coord = colisActif.coordonneePointRelais ?? colisActif.coordonneeActuelle else { continue }
            let region = CLCircularRegion(center: coord, radius: min(150, rayonMax), identifier: "\(prefixe)\(colisActif.id.uuidString)")
            region.notifyOnEntry = true
            region.notifyOnExit = false
            manager.startMonitoring(for: region)
            ajoutes += 1
        }
        return ajoutes == 0
            ? "Aucun colis à retirer avec une position de relais enregistrée."
            : "\(ajoutes) zone(s) de retrait surveillée(s) à faible consommation."
    }

    func demanderEtLocaliser() {
        erreurMessage = nil
        switch manager.authorizationStatus {
        case .notDetermined:
            demandeEnAttente = true
            enLocalisation = true
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            enLocalisation = true
            manager.requestLocation()
        case .denied, .restricted:
            enLocalisation = false
            erreurMessage = "Autorise la localisation dans Réglages iOS › Kargo."
        @unknown default:
            enLocalisation = false
        }
    }

    func rafraichirSiAutorise() {
        guard estAutorise else { return }
        if let last = dernierePosition, Date().timeIntervalSince(last.timestamp) < 120 {
            return
        }
        if !enLocalisation {
            enLocalisation = true
            manager.requestLocation()
        }
    }

    func distanceMetres(vers coord: CLLocationCoordinate2D) -> CLLocationDistance? {
        guard let origine = dernierePosition else { return nil }
        return origine.distance(from: CLLocation(latitude: coord.latitude, longitude: coord.longitude))
    }

    func distanceFormatee(vers coord: CLLocationCoordinate2D) -> String? {
        guard let metres = distanceMetres(vers: coord) else { return nil }
        return TrajetEstimation.formaterDistance(metres)
    }

    private func cleCache(pour coord: CLLocationCoordinate2D) -> String {
        String(format: "%.4f,%.4f", coord.latitude, coord.longitude)
    }

    func estimationEnCache(vers coord: CLLocationCoordinate2D) -> TrajetEstimation? {
        guard let origine = dernierePosition else { return nil }
        let key = cleCache(pour: coord)
        guard let entry = cacheETA[key] else { return nil }
        let age = Date().timeIntervalSince(entry.estimation.calculeLe)
        let deplacement = origine.distance(from: entry.origine)
        guard age < 300, deplacement < 150 else { return nil }
        return entry.estimation
    }

    func calculerETA(vers coord: CLLocationCoordinate2D) async -> TrajetEstimation? {
        guard let origine = dernierePosition else { return nil }
        let key = cleCache(pour: coord)

        if let cached = estimationEnCache(vers: coord) {
            return cached
        }
        if calculsEnCours.contains(key) {
            return cacheETA[key]?.estimation
        }
        calculsEnCours.insert(key)
        defer { calculsEnCours.remove(key) }

        let destLoc = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        let distance = origine.distance(from: destLoc)

        let sourceItem = MKMapItem(location: origine, address: nil)
        let destItem = MKMapItem(location: destLoc, address: nil)

        let dureePied: TimeInterval?
        let dureeVoiture: TimeInterval?
        if distance <= 30_000 {
            async let pied = calculerDureeETA(source: sourceItem, destination: destItem, type: .walking)
            async let voiture = calculerDureeETA(source: sourceItem, destination: destItem, type: .automobile)
            (dureePied, dureeVoiture) = await (pied, voiture)
        } else {
            dureePied = nil
            dureeVoiture = await calculerDureeETA(source: sourceItem, destination: destItem, type: .automobile)
        }

        let est = TrajetEstimation(
            distanceMetres: distance,
            dureePiedSecondes: dureePied,
            dureeVoitureSecondes: dureeVoiture,
            calculeLe: Date()
        )
        cacheETA[key] = (est, origine)
        return est
    }

    private func calculerDureeETA(
        source: MKMapItem,
        destination: MKMapItem,
        type: MKDirectionsTransportType
    ) async -> TimeInterval? {
        let req = MKDirections.Request()
        req.source = source
        req.destination = destination
        req.transportType = type
        let directions = MKDirections(request: req)
        do {
            let response = try await directions.calculateETA()
            return response.expectedTravelTime
        } catch {
            return nil
        }
    }

    static func ouvrirDansPlans(coord: CLLocationCoordinate2D, nom: String, mode: ModeTrajet) {
        // Ne jamais transmettre à Plans une coordonnée absente, infinie ou hors plage.
        guard coord.latitude.isFinite,
              coord.longitude.isFinite,
              (-90.0...90.0).contains(coord.latitude),
              (-180.0...180.0).contains(coord.longitude) else { return }

        KargoHaptics.impact(.light)
        let placemark = MKPlacemark(coordinate: coord)
        let destination = MKMapItem(placemark: placemark)
        let nomNettoye = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        destination.name = nomNettoye.isEmpty ? "Emplacement du colis" : nomNettoye
        destination.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: mode.launchOption,
            MKLaunchOptionsMapTypeKey: MKMapType.standard.rawValue,
            MKLaunchOptionsShowsTrafficKey: false
        ])
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.autorisation = status
            if self.estAutorise {
                self.erreurMessage = nil
                if status == .authorizedAlways && UserDefaults.standard.bool(forKey: "kargo_rappels_proximite_v1") {
                    _ = self.configurerRappelsProximite(colis: KargoStore.shared.colis, actif: true)
                }
                if self.demandeEnAttente || self.dernierePosition == nil {
                    self.demandeEnAttente = false
                    self.enLocalisation = true
                    self.manager.requestLocation()
                }
            } else if self.estRefuse {
                self.demandeEnAttente = false
                self.enLocalisation = false
                self.erreurMessage = "Autorise la localisation dans Réglages iOS › Kargo."
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        guard region.identifier.hasPrefix("kargo-relay-"),
              let id = UUID(uuidString: String(region.identifier.dropFirst("kargo-relay-".count))) else { return }
        Task { @MainActor in
            guard let colis = KargoStore.shared.colis.first(where: { $0.id == id }) else { return }
            await NotificationsManager.shared.notifierProximiteRelais(colis: colis)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            self.dernierePosition = loc
            self.enLocalisation = false
            self.erreurMessage = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.enLocalisation = false
            if (error as? CLError)?.code == .denied {
                self.erreurMessage = "Autorise la localisation dans Réglages iOS › Kargo."
            }
        }
    }
}
