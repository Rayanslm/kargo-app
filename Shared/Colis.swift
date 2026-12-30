import Foundation
import CoreLocation
import SwiftUI

enum StatutColis: String, Codable, CaseIterable, Hashable {
    case ordered
    case shipped
    case inTransit = "in_transit"
    case outForDelivery = "out_for_delivery"
    case readyForPickup = "ready_for_pickup"
    case delivered
    case exception

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = StatutColis(rawValue: raw) ?? .inTransit
    }

    var libelle: String {
        switch self {
        case .ordered: return "Commandé"
        case .shipped: return "Expédié"
        case .inTransit: return "En transit"
        case .outForDelivery: return "En livraison"
        case .readyForPickup: return "À retirer"
        case .delivered: return "Livré / Retiré"
        case .exception: return "Incident"
        }
    }

    var libelleCourt: String {
        switch self {
        case .ordered: return "Cmd"
        case .shipped: return "Expédié"
        case .inTransit: return "Transit"
        case .outForDelivery: return "Livreur"
        case .readyForPickup: return "Retrait"
        case .delivered: return "Livré"
        case .exception: return "Alerte"
        }
    }

    var symbole: String {
        switch self {
        case .ordered: return "receipt"
        case .shipped: return "shippingbox.fill"
        case .inTransit: return "box.truck.fill"
        case .outForDelivery: return "bicycle"
        case .readyForPickup: return "shippingbox.and.arrow.down.fill"
        case .delivered: return "checkmark.seal.fill"
        case .exception: return "exclamationmark.triangle.fill"
        }
    }

    var etapeIndex: Int {
        switch self {
        case .ordered: return 0
        case .shipped: return 1
        case .inTransit: return 2
        case .outForDelivery: return 3
        case .readyForPickup: return 4
        case .delivered: return 5
        case .exception: return 2
        }
    }

    var progressionDefaut: Double {
        switch self {
        case .ordered: return 0.14
        case .shipped: return 0.32
        case .inTransit: return 0.58
        case .outForDelivery: return 0.85
        case .readyForPickup: return 0.95
        case .delivered: return 1.0
        case .exception: return 0.55
        }
    }

    /// Palette neutre commune ; le rouge reste réservé aux incidents.
    var couleur: Color {
        self == .exception ? Color(red: 0.84, green: 0.24, blue: 0.28) : Color.primary
    }
}

enum StatutRetour: String, Codable, CaseIterable, Identifiable, Hashable {
    case aPreparer
    case expedie
    case recu
    case remboursementEnAttente
    case rembourse

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .aPreparer: return "À préparer"
        case .expedie: return "Expédié"
        case .recu: return "Reçu par le vendeur"
        case .remboursementEnAttente: return "Remboursement en attente"
        case .rembourse: return "Remboursé"
        }
    }

    var symbole: String {
        switch self {
        case .aPreparer: return "shippingbox"
        case .expedie: return "shippingbox.fill"
        case .recu: return "checkmark.seal"
        case .remboursementEnAttente: return "clock"
        case .rembourse: return "eurosign.circle.fill"
        }
    }
}

struct EtapeColis: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var date: Date
    var titre: String
    var detail: String
    var lieu: String
    var statut: StatutColis
    var latitude: Double?
    var longitude: Double?
    var source: String? = nil
    var estTransfert: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case id, date, titre, detail, lieu, statut, latitude, longitude, source, estTransfert
    }

    init(
        id: UUID = UUID(),
        date: Date,
        titre: String,
        detail: String,
        lieu: String,
        statut: StatutColis,
        latitude: Double? = nil,
        longitude: Double? = nil,
        source: String? = nil,
        estTransfert: Bool? = nil
    ) {
        self.id = id
        self.date = date
        self.titre = titre
        self.detail = detail
        self.lieu = lieu
        self.statut = statut
        self.latitude = latitude
        self.longitude = longitude
        self.source = source
        self.estTransfert = estTransfert
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        date = try c.decode(Date.self, forKey: .date)
        titre = try c.decode(String.self, forKey: .titre)
        detail = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
        lieu = try c.decodeIfPresent(String.self, forKey: .lieu) ?? ""
        statut = try c.decode(StatutColis.self, forKey: .statut)
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        estTransfert = try c.decodeIfPresent(Bool.self, forKey: .estTransfert)
    }

    var coordonnee: CLLocationCoordinate2D? {
        guard let lat = latitude, let lon = longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}

enum TypePreuveColis: String, Codable, CaseIterable, Hashable, Identifiable {
    case photoPersonnelle = "photo_personnelle"
    case photoTransporteur = "photo_transporteur"
    case evenementTransporteur = "evenement_transporteur"
    case documentOfficiel = "document_officiel"

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .photoPersonnelle: return "Photo personnelle"
        case .photoTransporteur: return "Photo du transporteur"
        case .evenementTransporteur: return "Événement transporteur"
        case .documentOfficiel: return "Document officiel"
        }
    }

    var symbole: String {
        switch self {
        case .photoPersonnelle: return "camera.fill"
        case .photoTransporteur: return "camera.on.rectangle.fill"
        case .evenementTransporteur: return "checkmark.seal.fill"
        case .documentOfficiel: return "doc.text.fill"
        }
    }

    /// Catégories proposées pour une preuve ajoutée manuellement par l'utilisateur.
    static var choixUtilisateur: [TypePreuveColis] {
        [.photoPersonnelle, .documentOfficiel, .evenementTransporteur]
    }
}

/// Photo de preuve de livraison (POD) prise par le transporteur (API transporteur, 17TRACK ou e-mail Gmail).
/// Conservée séparément de la preuve personnelle (`preuveDepotFichier`) et jamais exposée dans les widgets ni Live Activities.
struct PreuvePhotoTransporteur: Codable, Hashable {
    var fichierLocal: String? = nil
    var urlDistante: String? = nil
    var urlPortailOfficiel: String? = nil
    var source: String? = nil
    var dateCapture: Date? = nil
    var legende: String? = nil

    var aFichierLocal: Bool {
        !(fichierLocal?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    var urlImageValide: URL? {
        guard let raw = urlDistante?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let parsed = URL(string: raw),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = parsed.host, !host.isEmpty else {
            return nil
        }
        return parsed
    }

    var urlPortailValide: URL? {
        guard let raw = urlPortailOfficiel?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let parsed = URL(string: raw),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = parsed.host, !host.isEmpty else {
            return nil
        }
        return parsed
    }

    var aContenu: Bool {
        aFichierLocal || urlImageValide != nil || urlPortailValide != nil
    }
}

/// Métadonnées de suivi en direct du livreur (GPS réel uniquement s'il est fourni par le transporteur,
/// créneau de passage, nombre d'arrêts restants et lien officiel de suivi en direct).
struct SuiviLivreur: Codable, Hashable {
    var latitude: Double?
    var longitude: Double?
    var arretsRestants: Int?
    var creneau: String?
    var urlSuiviEnDirect: String?
    var source: String?
    var dernierePositionDate: Date?

    var coordonnee: CLLocationCoordinate2D? {
        guard let lat = latitude, let lon = longitude,
              (-90.0...90.0).contains(lat), (-180.0...180.0).contains(lon),
              !(abs(lat) < 0.0001 && abs(lon) < 0.0001) else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var urlEnDirect: URL? {
        guard let raw = urlSuiviEnDirect?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let parsed = URL(string: raw),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = parsed.host, !host.isEmpty else {
            return nil
        }
        return parsed
    }

    var aInfosUtiles: Bool {
        coordonnee != nil
            || arretsRestants != nil
            || !(creneau?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            || urlEnDirect != nil
    }
}

/// Coordonnée de présentation interpolée, indépendante du GPS brut persisté.
struct CoordonneesColisAffichees: Equatable {
    let latitude: Double
    let longitude: Double
    init(_ coordonnee: CLLocationCoordinate2D) {
        latitude = coordonnee.latitude
        longitude = coordonnee.longitude
    }
    var coordonnee: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    func interpoler(vers cible: CoordonneesColisAffichees, fraction: Double) -> CoordonneesColisAffichees {
        let t = fraction.isFinite ? min(max(fraction, 0), 1) : 1
        return CoordonneesColisAffichees(CLLocationCoordinate2D(
            latitude: latitude + (cible.latitude - latitude) * t,
            longitude: longitude + (cible.longitude - longitude) * t
        ))
    }
}

struct Colis: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var numeroSuivi: String
    var nom: String
    var marchand: String
    var transporteurId: String
    var statut: StatutColis
    var progression: Double
    var progressionNormalisee: Double {
        guard progression.isFinite else { return 0 }
        return min(max(progression, 0), 1)
    }
    var etaTexte: String?
    var lieuActuel: String
    var latitude: Double?
    var longitude: Double?
    var etapes: [EtapeColis]
    var urlSuivi: String?
    var sourceEmail: Bool = false
    var estDemo: Bool = false
    var archive: Bool = false
    var dateAjout: Date = Date()
    var derniereMaj: Date = Date()
    var noteServeur: String?
    var codeRetrait: String?
    var noteRelais: String?
    var pickupLat: Double?
    var pickupLon: Double?
    var dateLimiteRetrait: Date?
    var rappelRetraitActif: Bool = false
    var dateLivraisonEstimee: Date?
    var estRetour: Bool = false
    var colisOrigineId: UUID? = nil
    var preuveDepotFichier: String? = nil
    var preuveType: TypePreuveColis? = nil
    var dateLivraison: Date? = nil
    var rappelRetractationActif: Bool = false
    var suiviLivreur: SuiviLivreur? = nil
    var photoTransporteur: PreuvePhotoTransporteur? = nil
    var dateLimiteRenvoi: Date? = nil
    var dateEnvoiRetour: Date? = nil
    var statutRetour: StatutRetour = .aPreparer
    var dateRemboursement: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, numeroSuivi, nom, marchand, transporteurId, statut, progression
        case etaTexte, lieuActuel, latitude, longitude, etapes, urlSuivi
        case sourceEmail, estDemo, archive, dateAjout, derniereMaj, noteServeur
        case codeRetrait, noteRelais, pickupLat, pickupLon, dateLimiteRetrait, rappelRetraitActif, dateLivraisonEstimee
        case estRetour, colisOrigineId, preuveDepotFichier, preuveType, dateLivraison, rappelRetractationActif, suiviLivreur, photoTransporteur
        case dateLimiteRenvoi, dateEnvoiRetour, statutRetour, dateRemboursement
    }

    init(
        id: UUID = UUID(),
        numeroSuivi: String,
        nom: String,
        marchand: String,
        transporteurId: String,
        statut: StatutColis,
        progression: Double,
        etaTexte: String? = nil,
        lieuActuel: String,
        latitude: Double? = nil,
        longitude: Double? = nil,
        etapes: [EtapeColis],
        urlSuivi: String? = nil,
        sourceEmail: Bool = false,
        estDemo: Bool = false,
        archive: Bool = false,
        dateAjout: Date = Date(),
        derniereMaj: Date = Date(),
        noteServeur: String? = nil,
        codeRetrait: String? = nil,
        noteRelais: String? = nil,
        pickupLat: Double? = nil,
        pickupLon: Double? = nil,
        dateLimiteRetrait: Date? = nil,
        rappelRetraitActif: Bool = false,
        dateLivraisonEstimee: Date? = nil,
        estRetour: Bool = false,
        colisOrigineId: UUID? = nil,
        preuveDepotFichier: String? = nil,
        preuveType: TypePreuveColis? = nil,
        dateLivraison: Date? = nil,
        rappelRetractationActif: Bool = false,
        suiviLivreur: SuiviLivreur? = nil,
        photoTransporteur: PreuvePhotoTransporteur? = nil,
        dateLimiteRenvoi: Date? = nil,
        dateEnvoiRetour: Date? = nil,
        statutRetour: StatutRetour = .aPreparer,
        dateRemboursement: Date? = nil
    ) {
        self.id = id
        self.numeroSuivi = numeroSuivi
        self.nom = nom
        self.marchand = marchand
        self.transporteurId = transporteurId
        self.statut = statut
        self.progression = progression
        self.etaTexte = etaTexte
        self.lieuActuel = lieuActuel
        self.latitude = latitude
        self.longitude = longitude
        self.etapes = etapes
        self.urlSuivi = urlSuivi
        self.sourceEmail = sourceEmail
        self.estDemo = estDemo
        self.archive = archive
        self.dateAjout = dateAjout
        self.derniereMaj = derniereMaj
        self.noteServeur = noteServeur
        self.codeRetrait = codeRetrait
        self.noteRelais = noteRelais
        self.pickupLat = pickupLat
        self.pickupLon = pickupLon
        self.dateLimiteRetrait = dateLimiteRetrait
        self.rappelRetraitActif = rappelRetraitActif
        self.dateLivraisonEstimee = dateLivraisonEstimee
        self.estRetour = estRetour
        self.colisOrigineId = colisOrigineId
        self.preuveDepotFichier = preuveDepotFichier
        self.preuveType = preuveType
        self.dateLivraison = dateLivraison
        self.rappelRetractationActif = rappelRetractationActif
        self.suiviLivreur = suiviLivreur
        self.photoTransporteur = photoTransporteur
        self.dateLimiteRenvoi = dateLimiteRenvoi
        self.dateEnvoiRetour = dateEnvoiRetour
        self.statutRetour = statutRetour
        self.dateRemboursement = dateRemboursement
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        numeroSuivi = try c.decode(String.self, forKey: .numeroSuivi)
        nom = try c.decode(String.self, forKey: .nom)
        marchand = try c.decode(String.self, forKey: .marchand)
        transporteurId = try c.decode(String.self, forKey: .transporteurId)
        statut = try c.decode(StatutColis.self, forKey: .statut)
        progression = try c.decode(Double.self, forKey: .progression)
        etaTexte = try c.decodeIfPresent(String.self, forKey: .etaTexte)
        lieuActuel = try c.decodeIfPresent(String.self, forKey: .lieuActuel) ?? ""
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        etapes = try c.decodeIfPresent([EtapeColis].self, forKey: .etapes) ?? []
        urlSuivi = try c.decodeIfPresent(String.self, forKey: .urlSuivi)
        sourceEmail = try c.decodeIfPresent(Bool.self, forKey: .sourceEmail) ?? false
        estDemo = try c.decodeIfPresent(Bool.self, forKey: .estDemo) ?? false
        archive = try c.decodeIfPresent(Bool.self, forKey: .archive) ?? false
        dateAjout = try c.decodeIfPresent(Date.self, forKey: .dateAjout) ?? Date()
        derniereMaj = try c.decodeIfPresent(Date.self, forKey: .derniereMaj) ?? Date()
        noteServeur = try c.decodeIfPresent(String.self, forKey: .noteServeur)
        codeRetrait = try c.decodeIfPresent(String.self, forKey: .codeRetrait)
        noteRelais = try c.decodeIfPresent(String.self, forKey: .noteRelais)
        pickupLat = try c.decodeIfPresent(Double.self, forKey: .pickupLat)
        pickupLon = try c.decodeIfPresent(Double.self, forKey: .pickupLon)
        dateLimiteRetrait = try c.decodeIfPresent(Date.self, forKey: .dateLimiteRetrait)
        rappelRetraitActif = try c.decodeIfPresent(Bool.self, forKey: .rappelRetraitActif) ?? false
        dateLivraisonEstimee = try c.decodeIfPresent(Date.self, forKey: .dateLivraisonEstimee)
        estRetour = try c.decodeIfPresent(Bool.self, forKey: .estRetour) ?? false
        colisOrigineId = try c.decodeIfPresent(UUID.self, forKey: .colisOrigineId)
        preuveDepotFichier = try c.decodeIfPresent(String.self, forKey: .preuveDepotFichier)
        preuveType = try c.decodeIfPresent(TypePreuveColis.self, forKey: .preuveType)
        dateLivraison = try c.decodeIfPresent(Date.self, forKey: .dateLivraison)
        rappelRetractationActif = try c.decodeIfPresent(Bool.self, forKey: .rappelRetractationActif) ?? false
        suiviLivreur = try c.decodeIfPresent(SuiviLivreur.self, forKey: .suiviLivreur)
        photoTransporteur = try c.decodeIfPresent(PreuvePhotoTransporteur.self, forKey: .photoTransporteur)
        dateLimiteRenvoi = try c.decodeIfPresent(Date.self, forKey: .dateLimiteRenvoi)
        dateEnvoiRetour = try c.decodeIfPresent(Date.self, forKey: .dateEnvoiRetour)
        statutRetour = try c.decodeIfPresent(StatutRetour.self, forKey: .statutRetour) ?? .aPreparer
        dateRemboursement = try c.decodeIfPresent(Date.self, forKey: .dateRemboursement)
    }

    var transporteur: Transporteur {
        Transporteur.trouver(transporteurId)
    }

    var urlOfficielle: URL? {
        let candidate: URL?
        if let u = urlSuivi, let parsed = URL(string: u) {
            candidate = parsed
        } else {
            candidate = transporteur.url(pour: numeroSuivi)
        }
        guard let url = candidate,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    /// Lien de suivi livreur en direct (Predict / Live Tracking officiel si fourni ou connu pour le transporteur).
    var urlSuiviLivreurOfficiel: URL? {
        if let direct = suiviLivreur?.urlEnDirect {
            return direct
        }
        return urlOfficielle
    }

    var coordonneePointRelais: CLLocationCoordinate2D? {
        guard let lat = pickupLat, let lon = pickupLon else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var dernierEvenement: EtapeColis? { etapes.max { $0.date < $1.date } }

    /// Statut canonique calculé à partir du dernier événement réel.
    var statutEffectif: StatutColis {
        guard let dernierEvenement else { return statut }
        let texte = (dernierEvenement.titre + " " + dernierEvenement.detail)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .lowercased()
        let disponibleAuRetrait =
            (texte.contains("disponible") && (texte.contains("relais") || texte.contains("locker") || texte.contains("consigne") || texte.contains("bureau de poste") || texte.contains("point de retrait")))
            || (texte.contains("mis a disposition") && (texte.contains("relais") || texte.contains("consigne") || texte.contains("locker") || texte.contains("bureau de poste")))
            || texte.contains("a retirer")
            || texte.contains("ready for pickup")
            || texte.contains("ready for collection")
            || texte.contains("available for pickup")
            || texte.contains("available for collection")
            || texte.contains("available at the parcel shop")
            || texte.contains("delivered to the parcel shop")
            || texte.contains("delivered to the locker")
        if disponibleAuRetrait { return .readyForPickup }
        return dernierEvenement.statut
    }

    var estDisponibleRetrait: Bool { statutEffectif == .readyForPickup }
    var afficheSuiviLivreur: Bool { statutEffectif == .outForDelivery && !estDisponibleRetrait }
    var affichePredictionLivraison: Bool { estActif && !estDisponibleRetrait }
    var dateDernierEvenement: Date? { dernierEvenement?.date }

    var estEnPointRelais: Bool {
        estDisponibleRetrait || aUnCodeRetrait || !(noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    /// Destination lisible pour les Activités en direct : locker, relais ou domicile.
    var libelleDestinationLiveActivity: String {
        guard estEnPointRelais else { return "Livraison à domicile" }
        let source = [
            noteRelais ?? "",
            lieuActuel,
            dernierEvenement?.titre ?? "",
            dernierEvenement?.detail ?? ""
        ].joined(separator: " ").folding(
            options: [.diacriticInsensitive, .caseInsensitive],
            locale: Locale(identifier: "fr_FR")
        ).lowercased()
        let estLocker = ["locker", "consigne", "amazon hub", "parcel locker", "inpost box", "lockers"].contains { source.contains($0) }
        return estLocker ? "À retirer au locker" : "À retirer en point relais"
    }

    /// Position la plus précise du colis : privilégie le point relais géocodé s'il est disponible en relais ou sans étape GPS.
    var coordonneeActuelle: CLLocationCoordinate2D? {
        if let relay = coordonneePointRelais, (statutEffectif == .outForDelivery || estDisponibleRetrait || (latitude == nil && longitude == nil)) {
            return relay
        }
        if let lat = latitude, let lon = longitude {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        if let etapeCoord = etapes.sorted(by: { $0.date > $1.date }).first(where: { $0.coordonnee != nil })?.coordonnee {
            return etapeCoord
        }
        return coordonneePointRelais
    }

    var lieuExactAffiche: String {
        if let relay = coordonneePointRelais,
           (statutEffectif == .outForDelivery || estDisponibleRetrait || (latitude == nil && longitude == nil)),
           let note = noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            _ = relay
            return note
        }
        if !lieuActuel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return lieuActuel
        }
        if let note = noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            return note
        }
        return transporteur.nom
    }

    var dateDernierePosition: Date {
        if let last = etapes.sorted(by: { $0.date > $1.date }).first(where: { $0.coordonnee != nil })?.date {
            return max(last, derniereMaj)
        }
        return derniereMaj
    }

    /// Coordonnées ordonnées chronologiquement (départ → arrivée → point relais éventuel) pour tracer la polyline.
    var itineraire: [CLLocationCoordinate2D] {
        var ordonnes = etapes.sorted { $0.date < $1.date }.compactMap { $0.coordonnee }
        if let relay = coordonneePointRelais {
            ordonnes.append(relay)
        }
        var uniques: [CLLocationCoordinate2D] = []
        for pt in ordonnes {
            if let last = uniques.last,
               abs(last.latitude - pt.latitude) < 0.002 && abs(last.longitude - pt.longitude) < 0.002 {
                continue
            }
            uniques.append(pt)
        }
        return uniques
    }

    var estActif: Bool {
        !archive && statutEffectif != .delivered
    }

    var donneesAnciennes: Bool {
        estActif && !estDemo && Date().timeIntervalSince(derniereMaj) > 48 * 3600
    }

    var typePreuveAffiche: TypePreuveColis {
        if let preuveType { return preuveType }
        if photoTransporteur?.aContenu == true { return .photoTransporteur }
        if preuveDepotFichier != nil { return .photoPersonnelle }
        return .evenementTransporteur
    }

    var dateLivraisonPourCalendrier: Date? {
        if let dateLivraisonEstimee { return dateLivraisonEstimee }
        guard let texte = etaTexte?.trimmingCharacters(in: .whitespacesAndNewlines), !texte.isEmpty else {
            return nil
        }
        let lower = texte.lowercased()
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        if lower.contains("aujourd") {
            return cal.date(bySettingHour: 14, minute: 0, second: 0, of: today)
        }
        if lower.contains("demain") {
            return cal.date(byAdding: .day, value: 1, to: today).flatMap {
                cal.date(bySettingHour: 14, minute: 0, second: 0, of: $0)
            }
        }
        if let range = lower.range(of: "dans\\s+(\\d+)", options: .regularExpression) {
            let digits = lower[range].filter(\.isNumber)
            if let days = Int(digits) {
                return cal.date(byAdding: .day, value: days, to: today).flatMap {
                    cal.date(bySettingHour: 14, minute: 0, second: 0, of: $0)
                }
            }
        }
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: texte) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "fr_FR")
        for fmt in ["yyyy-MM-dd", "dd/MM/yyyy", "dd MMM yyyy"] {
            df.dateFormat = fmt
            if let d = df.date(from: texte) {
                return cal.date(bySettingHour: 14, minute: 0, second: 0, of: d) ?? d
            }
        }
        return nil
    }

    /// Libellé clair du compte à rebours ETA ("Aujourd'hui", "Demain", "Dans 3 jours").
    var compteAReboursETA: String? {
        if let target = dateLivraisonPourCalendrier {
            let cal = Calendar.current
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: target)).day ?? 0
            if days < 0 { return "Livraison imminente" }
            if days == 0 { return "Aujourd'hui" }
            if days == 1 { return "Demain" }
            return "Dans \(days) jours"
        }
        if let eta = etaTexte?.trimmingCharacters(in: .whitespacesAndNewlines), !eta.isEmpty {
            return eta
        }
        return nil
    }

    /// Indique si ce colis actif est prévu en livraison pour la journée (Live Activity automatique).
    func estLivraisonAujourdhui(maintenant: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard estActif else { return false }
        if statutEffectif == .outForDelivery {
            return true
        }
        if let est = dateLivraisonEstimee, calendar.isDate(est, inSameDayAs: maintenant) {
            return true
        }
        if let rawEta = etaTexte?.trimmingCharacters(in: .whitespacesAndNewlines), !rawEta.isEmpty {
            let low = rawEta.lowercased()
            let marqueursJour = [
                "aujourd", "today", "ce soir", "ce matin", "cet après-midi", "cet apres-midi",
                "dans la journée", "dans la journee", "en cours de livraison", "avant 18", "avant 19",
                "avant 20", "avant 21", "avant 13", "entre 8h", "entre 9h", "entre 10h", "entre 14h"
            ]
            if marqueursJour.contains(where: { low.contains($0) }) {
                return true
            }
            if let d = dateLivraisonPourCalendrier, calendar.isDate(d, inSameDayAs: maintenant) {
                return true
            }
        }
        return false
    }

    var estLivraisonAujourdhui: Bool {
        estLivraisonAujourdhui(maintenant: Date(), calendar: .current)
    }

    /// Durée écoulée depuis la première étape d'expédition.
    var dureeDepuisExpedition: String? {
        guard let premiere = etapes.min(by: { $0.date < $1.date })?.date else { return nil }
        let jours = max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: premiere), to: Calendar.current.startOfDay(for: Date())).day ?? 0)
        if jours == 0 { return "Expédié aujourd'hui" }
        if jours == 1 { return "En route depuis 1 jour" }
        return "En route depuis \(jours) jours"
    }

    var dateLivraisonReelle: Date? {
        guard statutEffectif == .delivered else { return nil }
        return dateLivraison ?? etapes.filter { $0.statut == .delivered }.max(by: { $0.date < $1.date })?.date
    }

    /// Date limite légale de rétractation (14 jours après livraison pour un colis hors retour).
    var dateLimiteRetractation: Date? {
        guard !estRetour, let liv = dateLivraison ?? (statutEffectif == .delivered ? dateLivraisonReelle : nil) else {
            return nil
        }
        return Calendar.current.date(byAdding: .day, value: 14, to: liv)
    }

    var joursRestantsRetractation: Int? {
        guard let limite = dateLimiteRetractation else { return nil }
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: limite)).day
    }

    var estDansFenetreRetractation: Bool {
        guard !estRetour, statut == .delivered, let jours = joursRestantsRetractation else { return false }
        return jours >= 0 && jours <= 14
    }

    var aUnCodeRetrait: Bool {
        !(codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    static func exemplesDemo() -> [Colis] {
        let now = Date()
        func h(_ hoursAgo: Double) -> Date { now.addingTimeInterval(-hoursAgo * 3600) }
        return [
            Colis(
                numeroSuivi: "LP00648291045123",
                nom: "Clavier mécanique Low-Profile",
                marchand: "AliExpress",
                transporteurId: "cainiao",
                statut: .inTransit,
                progression: 0.68,
                etaTexte: "Demain · 14h–18h",
                lieuActuel: "Roissy CDG, France",
                latitude: 49.0097,
                longitude: 2.5479,
                etapes: [
                    EtapeColis(date: h(6), titre: "Dédouanement import terminé", detail: "Le colis a quitté la plateforme aéroportuaire de Roissy CDG.", lieu: "Roissy CDG", statut: .inTransit, latitude: 49.0097, longitude: 2.5479),
                    EtapeColis(date: h(28), titre: "Arrivé en Europe", detail: "Enregistrement au hub européen de Liège.", lieu: "Liège", statut: .inTransit, latitude: 50.6326, longitude: 5.5797),
                    EtapeColis(date: h(76), titre: "Vol cargo parti", detail: "Vol international en direction de l'Europe.", lieu: "Hong Kong", statut: .inTransit, latitude: 22.3193, longitude: 114.1694),
                    EtapeColis(date: h(110), titre: "Expédié par le vendeur", detail: "Pris en charge par Cainiao au centre de tri.", lieu: "Shenzhen", statut: .shipped, latitude: 22.5431, longitude: 114.0579),
                    EtapeColis(date: h(126), titre: "Commande confirmée", detail: "Étiquette de transport générée.", lieu: "Shenzhen", statut: .ordered, latitude: 22.5431, longitude: 114.0579),
                ],
                urlSuivi: "https://global.cainiao.com/detail.htm?mailNoList=LP00648291045123",
                sourceEmail: true,
                estDemo: true,
                dateAjout: h(126),
                derniereMaj: h(6),
                noteServeur: "Colis de démonstration"
            ),
            Colis(
                numeroSuivi: "XT482910537FR",
                nom: "Coque MagSafe transparente",
                marchand: "Apple",
                transporteurId: "chronopost",
                statut: .outForDelivery,
                progression: 0.88,
                etaTexte: "Aujourd'hui · avant 18h",
                lieuActuel: "Relais Pickup · 42 rue de Rennes, Paris",
                latitude: 48.853041,
                longitude: 2.332456,
                etapes: [
                    EtapeColis(date: h(1.5), titre: "Disponible en point relais", detail: "Votre colis vous attend au Relais Pickup 42 rue de Rennes.", lieu: "42 rue de Rennes, Paris", statut: .outForDelivery, latitude: 48.853041, longitude: 2.332456),
                    EtapeColis(date: h(8), titre: "Arrivé à l'agence de distribution", detail: "Tri final effectué à Gennevilliers.", lieu: "Gennevilliers", statut: .inTransit, latitude: 48.9333, longitude: 2.3000),
                    EtapeColis(date: h(22), titre: "En transit", detail: "Départ du hub national de Corbas.", lieu: "Lyon", statut: .inTransit, latitude: 45.7640, longitude: 4.8357),
                    EtapeColis(date: h(30), titre: "Pris en charge", detail: "Remis au transporteur par l'expéditeur.", lieu: "Lyon", statut: .shipped, latitude: 45.7640, longitude: 4.8357),
                ],
                urlSuivi: "https://www.chronopost.fr/tracking-no-cms/suivi-page?langue=fr&listeNumerosLT=XT482910537FR",
                sourceEmail: true,
                estDemo: true,
                dateAjout: h(30),
                derniereMaj: h(1.5),
                noteServeur: "Colis de démonstration",
                codeRetrait: "482910",
                noteRelais: "Relais Pickup, 42 rue de Rennes, 75006 Paris",
                pickupLat: 48.853041,
                pickupLon: 2.332456,
                dateLimiteRetrait: Calendar.current.date(byAdding: .day, value: 6, to: Date())
            ),
            Colis(
                numeroSuivi: "6A91827364551",
                nom: "Baskets retro running",
                marchand: "Vinted",
                transporteurId: "colissimo",
                statut: .shipped,
                progression: 0.34,
                etaTexte: "Dans 2–3 jours",
                lieuActuel: "Bordeaux, France",
                latitude: 44.8378,
                longitude: -0.5792,
                etapes: [
                    EtapeColis(date: h(12), titre: "Pris en charge par Colissimo", detail: "Dépôt en bureau de poste confirmé.", lieu: "Bordeaux", statut: .shipped, latitude: 44.8378, longitude: -0.5792),
                    EtapeColis(date: h(20), titre: "Étiquette créée", detail: "Colis en préparation par le vendeur.", lieu: "Bordeaux", statut: .ordered, latitude: 44.8378, longitude: -0.5792),
                ],
                urlSuivi: "https://www.laposte.fr/outils/suivre-vos-envois?code=6A91827364551",
                sourceEmail: false,
                estDemo: true,
                dateAjout: h(20),
                derniereMaj: h(12),
                noteServeur: "Colis de démonstration"
            ),
        ]
    }
}
