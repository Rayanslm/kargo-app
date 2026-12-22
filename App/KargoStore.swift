import Foundation
import Observation
import WidgetKit

@MainActor
@Observable
final class KargoStore {
    static let shared = KargoStore()

    var colis: [Colis] = []
    var serveurURL: String = UserDefaults.standard.string(forKey: TrackingClient.serverURLKey) ?? TrackingClient.defaultServerURL {
        didSet {
            UserDefaults.standard.set(serveurURL, forKey: TrackingClient.serverURLKey)
        }
    }
    var urlServeurActive: String?
    var enChargement = false
    var enSyncGmail = false
    var serveurEnLigne: Bool?
    var gmailStatus: GmailStatusResponse = GmailStatusResponse(connected: false, email_masked: nil, last_sync: nil, found_count: 0, error: nil)
    var bandeau: String?
    var colisSelectionnePourDetail: UUID?
    var dernierScanGmailCount = 0

    private let client = TrackingClient()
    private let fileURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.fileURL = docs.appendingPathComponent("kargo_colis_v1.json")
        charger()
        if colis.isEmpty {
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
        colis.filter { $0.archive }.sorted { $0.derniereMaj > $1.derniereMaj }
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

    var nomConnexionServeur: String {
        guard let active = urlServeurActive else { return "mini-PC" }
        if active.contains("192.168.") { return "LAN" }
        if active.contains("100.") { return "Tailscale" }
        return "mini-PC"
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
            let res = try await client.health(baseURL: serveurURL)
            serveurEnLigne = true
            urlServeurActive = res.usedBaseURL
            if let st = try? await client.gmailStatus(baseURL: res.usedBaseURL) {
                gmailStatus = st.status
            }
        } catch {
            serveurEnLigne = false
            urlServeurActive = nil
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
        await rafraichir(colisId: nouveau.id, force: true)
    }

    func rafraichirTout(silencieux: Bool = false) async {
        enChargement = true
        defer { enChargement = false }
        await verifierServeur()

        let cibles = colisActifs.filter { !$0.estDemo }
        guard !cibles.isEmpty else {
            if !silencieux {
                afficherBandeau(serveurEnLigne == true ? "Serveur Kargo connecté (\(nomConnexionServeur))." : "Hors ligne — données locales.")
            }
            return
        }

        var majOk = 0
        var echecs = 0

        if serveurEnLigne == true {
            do {
                let items = cibles.map { (number: $0.numeroSuivi, carrierId: $0.transporteurId) }
                let batch = try await client.trackBatch(baseURL: urlServeurActive ?? serveurURL, items: items, force: true)
                urlServeurActive = batch.usedBaseURL
                serveurEnLigne = true

                var parNumero: [String: ServerTrackResponse] = [:]
                for r in batch.results {
                    parNumero[Transporteur.normaliser(r.tracking_number)] = r
                }
                for cible in cibles {
                    if let res = parNumero[Transporteur.normaliser(cible.numeroSuivi)] {
                        await appliquerReponseServeur(res, colisId: cible.id)
                        majOk += 1
                    } else {
                        echecs += 1
                    }
                }
            } catch {
                // Fallback TaskGroup individuel (et Cainiao direct si mini-PC tombe)
                serveurEnLigne = false
                let ids = cibles.map(\.id)
                let resultats = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
                    for id in ids {
                        group.addTask {
                            await self.rafraichir(colisId: id, force: true)
                        }
                    }
                    var acc: [Bool] = []
                    for await ok in group { acc.append(ok) }
                    return acc
                }
                majOk = resultats.filter { $0 }.count
                echecs = resultats.filter { !$0 }.count
            }
        } else {
            // Hors ligne : tente le fallback direct en parallèle
            let ids = cibles.map(\.id)
            let resultats = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
                for id in ids {
                    group.addTask {
                        await self.rafraichir(colisId: id, force: true)
                    }
                }
                var acc: [Bool] = []
                for await ok in group { acc.append(ok) }
                return acc
            }
            majOk = resultats.filter { $0 }.count
            echecs = resultats.filter { !$0 }.count
        }

        if !silencieux {
            if majOk > 0 && echecs == 0 {
                afficherBandeau("\(majOk) colis actualisé(s).")
            } else if majOk > 0 && echecs > 0 {
                afficherBandeau("\(majOk) actualisé(s), \(echecs) hors ligne.")
            } else {
                afficherBandeau("Actualisation impossible — vérifie Tailscale ou le Wi-Fi.")
            }
        }
    }

    private func appliquerReponseServeur(_ res: ServerTrackResponse, colisId: UUID) async {
        guard let i = colis.firstIndex(where: { $0.id == colisId }) else { return }
        let ancien = colis[i].statut
        colis[i].transporteurId = res.carrier
        colis[i].urlSuivi = res.tracking_url
        colis[i].derniereMaj = Date()
        colis[i].noteServeur = res.note

        if res.live && !res.events.isEmpty {
            colis[i].statut = StatutColis(rawValue: res.status) ?? .inTransit
            colis[i].progression = max(0.08, min(1.0, res.progress))
            colis[i].etaTexte = res.eta
            if let eta = res.eta {
                colis[i].dateLivraisonEstimee = TrackingClient.parseDate(eta)
            }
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
        if updated.statut == .delivered {
            NotificationsManager.shared.annulerRappelRetrait(colisId: updated.id)
        }
        sauvegarder()
        NotificationsManager.shared.notifierChangementStatut(colis: updated, ancienStatut: ancien)
        await LiveActivityManager.shared.mettreAJour(colis: updated)
    }

    @discardableResult
    func rafraichir(colisId: UUID, force: Bool = false) async -> Bool {
        guard let idx = colis.firstIndex(where: { $0.id == colisId }) else { return false }
        if colis[idx].estDemo { return true }
        let ancien = colis[idx].statut
        let numero = colis[idx].numeroSuivi
        let carrierId = colis[idx].transporteurId

        do {
            let res = try await client.track(baseURL: urlServeurActive ?? serveurURL, number: numero, carrierId: carrierId, force: force)
            serveurEnLigne = true
            urlServeurActive = res.usedBaseURL
            await appliquerReponseServeur(res.response, colisId: colisId)
            return true
        } catch {
            serveurEnLigne = false
            // Fallback direct Cainiao
            if ["cainiao", "yunexpress", "yanwen", "fourpx", "shein", "jtexpress"].contains(carrierId) {
                let events = await client.trackCainiaoDirect(number: numero)
                if !events.isEmpty, let i = colis.firstIndex(where: { $0.id == colisId }) {
                    colis[i].etapes = events
                    colis[i].statut = events[0].statut
                    colis[i].progression = events[0].statut.progressionDefaut
                    colis[i].lieuActuel = events[0].lieu
                    colis[i].derniereMaj = Date()
                    let updated = colis[i]
                    if updated.statut == .delivered {
                        NotificationsManager.shared.annulerRappelRetrait(colisId: updated.id)
                    }
                    sauvegarder()
                    NotificationsManager.shared.notifierChangementStatut(colis: updated, ancienStatut: ancien)
                    await LiveActivityManager.shared.mettreAJour(colis: updated)
                    return true
                }
            }
            return false
        }
    }

    func connecterGmail(email: String, appPassword: String) async throws {
        let res = try await client.gmailConnect(baseURL: urlServeurActive ?? serveurURL, email: email, appPassword: appPassword)
        gmailStatus = res.status
        urlServeurActive = res.usedBaseURL
        serveurEnLigne = true
        afficherBandeau("Gmail connecté !")
    }

    func deconnecterGmail() async throws {
        let res = try await client.gmailDisconnect(baseURL: urlServeurActive ?? serveurURL)
        gmailStatus = res.status
        urlServeurActive = res.usedBaseURL
        afficherBandeau("Gmail déconnecté.")
    }

    /// Analyse la boîte Gmail et renvoie les colis détectés pour prévisualisation sélective avant import.
    func analyserGmail(days: Int = 45) async throws -> (parcels: [GmailParcelDTO], scanned: Int) {
        enSyncGmail = true
        defer { enSyncGmail = false }
        let res = try await client.gmailSync(baseURL: urlServeurActive ?? serveurURL, days: days)
        urlServeurActive = res.usedBaseURL
        serveurEnLigne = true
        dernierScanGmailCount = res.sync.scanned
        if let st = try? await client.gmailStatus(baseURL: res.usedBaseURL) {
            gmailStatus = st.status
        }
        return (res.sync.parcels, res.sync.scanned)
    }

    func estDejaSuivi(_ trackingNumber: String) -> Bool {
        let code = Transporteur.normaliser(trackingNumber)
        return colis.contains { $0.numeroSuivi == code }
    }

    /// Importe les colis sélectionnés depuis l'aperçu Gmail et déclenche automatiquement leur suivi live.
    func importerColisGmail(_ selection: [GmailParcelDTO]) async -> Int {
        var nouveauxIds: [UUID] = []
        for dto in selection {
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
            nouveauxIds.append(c.id)
        }
        sauvegarder()
        if !nouveauxIds.isEmpty {
            afficherBandeau("\(nouveauxIds.count) colis importé(s) · actualisation…")
            await withTaskGroup(of: Void.self) { group in
                for id in nouveauxIds {
                    group.addTask {
                        await self.rafraichir(colisId: id)
                    }
                }
            }
        }
        return nouveauxIds.count
    }

    func synchroniserGmail(days: Int = 45) async throws -> Int {
        let scan = try await analyserGmail(days: days)
        let nouveaux = scan.parcels.filter { !estDejaSuivi($0.tracking_number) }
        if nouveaux.isEmpty {
            afficherBandeau("Aucun nouveau colis trouvé (\(scan.scanned) e-mails analysés).")
            return 0
        }
        return await importerColisGmail(nouveaux)
    }

    func archiver(_ id: UUID, archive: Bool = true) {
        guard let i = colis.firstIndex(where: { $0.id == id }) else { return }
        colis[i].archive = archive
        if archive {
            NotificationsManager.shared.annulerRappelRetrait(colisId: id)
            Task { await LiveActivityManager.shared.desepingler(colisId: id.uuidString) }
        }
        sauvegarder()
        afficherBandeau(archive ? "Colis archivé." : "Colis restauré.")
    }

    func renommer(_ id: UUID, nouveauNom: String) {
        guard let i = colis.firstIndex(where: { $0.id == id }) else { return }
        let propre = nouveauNom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return }
        colis[i].nom = propre
        let updated = colis[i]
        sauvegarder()
        Task { await LiveActivityManager.shared.mettreAJour(colis: updated) }
    }

    func modifierColis(
        id: UUID,
        nom: String,
        transporteurId: String,
        marchand: String,
        codeRetrait: String,
        noteRelais: String,
        dateLimiteRetrait: Date?,
        rappelRetraitActif: Bool
    ) async {
        guard let i = colis.firstIndex(where: { $0.id == id }) else { return }
        let propreNom = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        let propreMarchand = marchand.trimmingCharacters(in: .whitespacesAndNewlines)
        let proprePin = codeRetrait.trimmingCharacters(in: .whitespacesAndNewlines)
        let propreNote = noteRelais.trimmingCharacters(in: .whitespacesAndNewlines)

        if !propreNom.isEmpty { colis[i].nom = propreNom }
        colis[i].transporteurId = transporteurId
        colis[i].urlSuivi = Transporteur.trouver(transporteurId).url(pour: colis[i].numeroSuivi)?.absoluteString
        colis[i].marchand = propreMarchand.isEmpty ? Transporteur.trouver(transporteurId).nom : propreMarchand
        colis[i].codeRetrait = proprePin.isEmpty ? nil : proprePin
        colis[i].noteRelais = propreNote.isEmpty ? nil : propreNote
        colis[i].dateLimiteRetrait = dateLimiteRetrait
        colis[i].rappelRetraitActif = rappelRetraitActif && dateLimiteRetrait != nil
        colis[i].derniereMaj = Date()

        let updated = colis[i]
        sauvegarder()
        await LiveActivityManager.shared.mettreAJour(colis: updated)

        if let msgRappel = await NotificationsManager.shared.programmerRappelRetrait(colis: updated) {
            afficherBandeau(msgRappel)
        } else {
            afficherBandeau("Modifications enregistrées.")
        }
    }

    func marquerCommeLivre(_ id: UUID) {
        guard let i = colis.firstIndex(where: { $0.id == id }) else { return }
        let ancien = colis[i].statut
        colis[i].statut = .delivered
        colis[i].progression = 1.0
        colis[i].derniereMaj = Date()
        colis[i].etapes.insert(
            EtapeColis(
                date: Date(),
                titre: "Marqué comme livré",
                detail: "Validation manuelle depuis Kargo.",
                lieu: colis[i].lieuActuel,
                statut: .delivered,
                latitude: colis[i].latitude,
                longitude: colis[i].longitude
            ),
            at: 0
        )
        let updated = colis[i]
        NotificationsManager.shared.annulerRappelRetrait(colisId: id)
        sauvegarder()
        NotificationsManager.shared.notifierChangementStatut(colis: updated, ancienStatut: ancien)
        Task { await LiveActivityManager.shared.mettreAJour(colis: updated) }
        afficherBandeau("Colis marqué comme livré !")
    }

    func supprimer(_ id: UUID) {
        colis.removeAll { $0.id == id }
        NotificationsManager.shared.annulerRappelRetrait(colisId: id)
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
        let demoIds = Set(colis.filter { $0.estDemo }.map { $0.id.uuidString })
        colis.removeAll { $0.estDemo }
        sauvegarder()
        if !demoIds.isEmpty {
            Task { await LiveActivityManager.shared.desepinglerSiPresent(ids: demoIds) }
        }
    }
}
