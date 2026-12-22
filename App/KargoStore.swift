import Foundation
import Observation
import WidgetKit

@MainActor
@Observable
final class KargoStore {
    var colis: [Colis] = []
    var serveurURL: String = UserDefaults.standard.string(forKey: TrackingClient.serverURLKey) ?? TrackingClient.defaultServerURL {
        didSet {
            UserDefaults.standard.set(serveurURL, forKey: TrackingClient.serverURLKey)
        }
    }
    var enChargement = false
    var enSyncGmail = false
    var serveurEnLigne: Bool?
    var gmailStatus: GmailStatusResponse = GmailStatusResponse(connected: false, email_masked: nil, last_sync: nil, found_count: 0, error: nil)
    var bandeau: String?
    var colisSelectionnePourDetail: UUID?

    private let client = TrackingClient()
    private let fileURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.fileURL = docs.appendingPathComponent("kargo_colis_v1.json")
        charger()
        if colis.isEmpty {
            // Premier lancement : charge les exemples de démo pour montrer carte, widgets & Live Activity immédiatement
            colis = Colis.exemplesDemo()
            sauvegarder()
        }
        synchroniserWidget()
    }

    var colisActifs: [Colis] {
        colis.filter { $0.estActif }.sorted { $0.derniereMaj > $1.derniereMaj }
    }

    var colisLivres: [Colis] {
        colis.filter { !$0.archive && $0.statut == .delivered }.sorted { $0.derniereMaj > $1.derniereMaj }
    }

    var colisArchives: [Colis] {
        colis.filter { $0.archive || $0.statut == .delivered }.sorted { $0.derniereMaj > $1.derniereMaj }
    }

    var nbEnLivraison: Int {
        colisActifs.filter { $0.statut == .outForDelivery }.count
    }

    var nbEnTransit: Int {
        colisActifs.filter { $0.statut == .inTransit || $0.statut == .shipped || $0.statut == .ordered }.count
    }

    var nbIncidents: Int {
        colisActifs.filter { $0.statut == .exception }.count
    }

    var aDesDemos: Bool {
        colis.contains { $0.estDemo }
    }

    func afficherBandeau(_ msg: String) {
        bandeau = msg
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if self.bandeau == msg {
                self.bandeau = nil
            }
        }
    }

    func charger() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Colis].self, from: data) else {
            return
        }
        colis = decoded
    }

    func sauvegarder() {
        if let data = try? JSONEncoder().encode(colis) {
            try? data.write(to: fileURL, options: .atomic)
        }
        synchroniserWidget()
    }

    func synchroniserWidget() {
        let items = colisActifs.prefix(5).map { c in
            WidgetColisItem(
                id: c.id.uuidString,
                nom: c.nom,
                transporteur: c.transporteur.nom,
                symbole: c.transporteur.symbole,
                statutRaw: c.statut.rawValue,
                statutLibelle: c.statut.libelle,
                progression: c.progression,
                lieu: c.lieuActuel,
                eta: c.etaTexte ?? ""
            )
        }
        let snap = WidgetSnapshot(
            misAJour: Date(),
            nbActifs: colisActifs.count,
            nbEnLivraison: nbEnLivraison,
            nbLivres: colisLivres.count,
            items: Array(items)
        )
        WidgetSnapshot.sauvegarder(snap)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func verifierServeur() async {
        do {
            _ = try await client.health(baseURL: serveurURL)
            serveurEnLigne = true
            gmailStatus = (try? await client.gmailStatus(baseURL: serveurURL)) ?? gmailStatus
        } catch {
            serveurEnLigne = false
        }
    }

    func ajouterColis(numeroRaw: String, nom: String, marchand: String, transporteurId: String) async {
        let numero = Transporteur.normaliser(numeroRaw)
        guard !numero.isEmpty else { return }

        if colis.contains(where: { $0.numeroSuivi == numero }) {
            afficherBandeau("Ce colis est déjà suivi.")
            return
        }

        let tr = transporteurId == "auto" ? Transporteur.detecter(numero) : Transporteur.trouver(transporteurId)
        let nouveau = Colis(
            numeroSuivi: numero,
            nom: nom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Colis \(tr.nom)" : nom.trimmingCharacters(in: .whitespacesAndNewlines),
            marchand: marchand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? tr.nom : marchand.trimmingCharacters(in: .whitespacesAndNewlines),
            transporteurId: tr.id,
            statut: .ordered,
            progression: 0.14,
            etaTexte: nil,
            lieuActuel: "",
            latitude: nil,
            longitude: nil,
            etapes: [
                EtapeColis(date: Date(), titre: "Colis ajouté à Kargo", detail: "Suivi initialisé auprès de \(tr.nom).", lieu: "", statut: .ordered)
            ],
            urlSuivi: tr.url(pour: numero)?.absoluteString,
            sourceEmail: false,
            estDemo: false
        )
        colis.insert(nouveau, at: 0)
        sauvegarder()
        afficherBandeau("Colis ajouté · actualisation…")
        await rafraichir(colisId: nouveau.id)
    }

    func rafraichirTout() async {
        enChargement = true
        defer { enChargement = false }
        await verifierServeur()
        let ids = colisActifs.filter { !$0.estDemo }.map(\.id)
        for id in ids {
            await rafraichir(colisId: id)
        }
        if ids.isEmpty {
            afficherBandeau(serveurEnLigne == true ? "Serveur Kargo connecté." : "Hors ligne — données locales.")
        } else {
            afficherBandeau("\(ids.count) colis actualisé(s).")
        }
    }

    func rafraichir(colisId: UUID) async {
        guard let idx = colis.firstIndex(where: { $0.id == colisId }) else { return }
        if colis[idx].estDemo {
            return
        }
        let ancien = colis[idx].statut
        let numero = colis[idx].numeroSuivi
        let carrierId = colis[idx].transporteurId

        do {
            let res = try await client.track(baseURL: serveurURL, number: numero, carrierId: carrierId)
            serveurEnLigne = true
            guard let i = colis.firstIndex(where: { $0.id == colisId }) else { return }
            colis[i].transporteurId = res.carrier
            colis[i].urlSuivi = res.tracking_url
            colis[i].derniereMaj = Date()
            colis[i].noteServeur = res.note

            if res.live && !res.events.isEmpty {
                colis[i].statut = StatutColis(rawValue: res.status) ?? .inTransit
                colis[i].progression = max(0.08, min(1.0, res.progress))
                colis[i].etaTexte = res.eta
                colis[i].lieuActuel = res.current_location
                colis[i].latitude = res.latitude
                colis[i].longitude = res.longitude
                colis[i].etapes = res.events.map { ev in
                    EtapeColis(
                        date: TrackingClient.parseDate(ev.date),
                        titre: ev.title,
                        detail: ev.description,
                        lieu: ev.location,
                        statut: StatutColis(rawValue: ev.status) ?? .inTransit,
                        latitude: ev.lat,
                        longitude: ev.lon
                    )
                }
            }
            let updated = colis[i]
            sauvegarder()
            NotificationsManager.shared.notifierChangementStatut(colis: updated, ancienStatut: ancien)
            await LiveActivityManager.shared.mettreAJour(colis: updated)
        } catch {
            serveurEnLigne = false
            // Fallback direct Cainiao
            if ["cainiao", "yunexpress", "yanwen", "fourpx", "shein"].contains(carrierId) {
                let events = await client.trackCainiaoDirect(number: numero)
                if !events.isEmpty, let i = colis.firstIndex(where: { $0.id == colisId }) {
                    colis[i].etapes = events
                    colis[i].statut = events[0].statut
                    colis[i].progression = events[0].statut.progressionDefaut
                    colis[i].lieuActuel = events[0].lieu
                    colis[i].derniereMaj = Date()
                    sauvegarder()
                }
            }
        }
    }

    func connecterGmail(email: String, appPassword: String) async throws {
        let st = try await client.gmailConnect(baseURL: serveurURL, email: email, appPassword: appPassword)
        gmailStatus = st
        serveurEnLigne = true
        afficherBandeau("Gmail connecté !")
    }

    func deconnecterGmail() async throws {
        let st = try await client.gmailDisconnect(baseURL: serveurURL)
        gmailStatus = st
        afficherBandeau("Gmail déconnecté.")
    }

    func synchroniserGmail(days: Int = 45) async throws -> Int {
        enSyncGmail = true
        defer { enSyncGmail = false }
        let res = try await client.gmailSync(baseURL: serveurURL, days: days)
        gmailStatus = (try? await client.gmailStatus(baseURL: serveurURL)) ?? gmailStatus
        var ajoutes = 0
        for dto in res.parcels {
            let code = Transporteur.normaliser(dto.tracking_number)
            if colis.contains(where: { $0.numeroSuivi == code }) {
                continue
            }
            let c = Colis(
                numeroSuivi: code,
                nom: dto.title.isEmpty ? "Colis \(dto.merchant)" : dto.title,
                marchand: dto.merchant,
                transporteurId: dto.carrier,
                statut: .shipped,
                progression: 0.30,
                etaTexte: nil,
                lieuActuel: "",
                latitude: nil,
                longitude: nil,
                etapes: [
                    EtapeColis(
                        date: TrackingClient.parseDate(dto.email_date),
                        titre: "Détecté dans Gmail",
                        detail: dto.email_subject,
                        lieu: "",
                        statut: .shipped
                    )
                ],
                urlSuivi: dto.tracking_url,
                sourceEmail: true,
                estDemo: false,
                dateAjout: TrackingClient.parseDate(dto.email_date)
            )
            colis.insert(c, at: 0)
            ajoutes += 1
        }
        sauvegarder()
        if ajoutes > 0 {
            afficherBandeau("\(ajoutes) nouveau(x) colis importé(s) depuis Gmail !")
        } else {
            afficherBandeau("Aucun nouveau colis trouvé (\(res.scanned) e-mails analysés).")
        }
        return ajoutes
    }

    func archiver(_ id: UUID, archive: Bool = true) {
        guard let i = colis.firstIndex(where: { $0.id == id }) else { return }
        colis[i].archive = archive
        sauvegarder()
        afficherBandeau(archive ? "Colis archivé." : "Colis restauré.")
    }

    func renommer(_ id: UUID, nouveauNom: String) {
        guard let i = colis.firstIndex(where: { $0.id == id }) else { return }
        let propre = nouveauNom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return }
        colis[i].nom = propre
        sauvegarder()
    }

    func supprimer(_ id: UUID) {
        colis.removeAll { $0.id == id }
        sauvegarder()
        Task { await LiveActivityManager.shared.desepingler(colisId: id.uuidString) }
    }

    func chargerDemos() {
        supprimerDemos()
        colis.append(contentsOf: Colis.exemplesDemo())
        sauvegarder()
        afficherBandeau("3 colis de démonstration ajoutés.")
    }

    func supprimerDemos() {
        colis.removeAll { $0.estDemo }
        sauvegarder()
    }
}
