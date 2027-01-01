import SwiftUI
import MapKit
import UIKit
import EventKit
import PhotosUI

private struct GroupeJourEtapes: Identifiable {
    let id: String
    let titre: String
    let items: [(indexGlobal: Int, etape: EtapeColis)]
}

private enum SourceZoomPreuve {
    case transporteur
    case personnelle
}

struct ColisDetailView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotionDetail
    @Environment(\.colorScheme) private var colorScheme
    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let colisId: UUID

    @State private var afficherSafari = false
    @State private var afficherSuiviLiveSafari = false
    @State private var afficherPortailPODSafari = false
    @State private var afficherEdition = false
    @State private var positionCarte: MapCameraPosition = .automatic
    @State private var copieOk = false
    @State private var copiePinOk = false
    @State private var pinMasque = false
    @State private var ajoutCalendrierEnCours = false
    @State private var liveManager = LiveActivityManager.shared
    @State private var locationManager = KargoLocationManager.shared
    @State private var trajetEstimation: TrajetEstimation?
    @State private var calculEtaEnCours = false
    @State private var afficherCreerRetour = false
    @State private var afficherGuichet = false
    @State private var ouvrirColisLieId: UUID?
    @State private var preuveSelection: PhotosPickerItem?
    @State private var typePreuveSelectionne: TypePreuveColis = .photoPersonnelle
    @State private var zoomActif: SourceZoomPreuve?
    @State private var afficherAlertLienPOD = false
    @State private var lienPODSaisi = ""
    @State private var chargementPOD = false
    @State private var predictionIA: PredictionIA?
    @State private var chargementIA = false
    @State private var detailIAOuvert = false
    @State private var historiqueComplet = false
    @State private var preuveImage: UIImage?
    @State private var podImage: UIImage?
    @State private var confirmerSuppression = false
    @State private var confirmerRetrait = false
    @State private var detailsSecondairesOuverts = false

    private var colis: Colis? {
        store.colis.first { $0.id == colisId }
    }

    private var opaciteFondTeinte: Double {
        colorScheme == .dark ? 0.14 : 0.10
    }

    private func pourcentage(_ val: Double) -> Int {
        guard val.isFinite else { return 0 }
        return Int((min(max(val, 0.0), 1.0) * 100.0).rounded())
    }

    var body: some View {
        ZStack {
            KargoGlassBackground()
            if let colis {
                contenu(colis)
            } else {
                ContentUnavailableView("Colis introuvable", systemImage: "shippingbox")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func textePartage(_ c: Colis) -> String {
        var lignes: [String] = [
            "Colis : \(c.nom)",
            "Transporteur : \(c.transporteur.nom)",
            "N° de suivi : \(c.numeroSuivi)",
            "Statut : \(c.statutEffectif.libelle) (\(pourcentage(c.progression)) %)",
        ]
        if let pin = c.codeRetrait, !pin.isEmpty {
            lignes.append("Code de retrait : \(pin)")
        }
        if let relais = c.noteRelais, !relais.isEmpty {
            lignes.append("Point relais : \(relais)")
        }
        if let eta = c.etaTexte, !eta.isEmpty {
            lignes.append("Livraison estimée : \(eta)")
        }
        if !c.lieuExactAffiche.isEmpty {
            lignes.append("Position : \(c.lieuExactAffiche)")
        }
        if let url = c.urlOfficielle {
            lignes.append("Suivi : \(url.absoluteString)")
        }
        return lignes.joined(separator: "\n")
    }

    private func texteReclamation(_ c: Colis) -> String {
        let date = (c.dateDernierEvenement ?? c.derniereMaj)
            .formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.wide).year().hour().minute())
        let evenement = c.dernierEvenement?.titre ?? c.statutEffectif.libelle
        var lignes = [
            "Bonjour,",
            "",
            "Je souhaite obtenir une vérification concernant mon colis dont le suivi n’évolue plus.",
            "Transporteur : \(c.transporteur.nom)",
            "Numéro de suivi : \(c.numeroSuivi)",
            "Dernier événement : \(evenement)",
            "Date du dernier événement : \(date)"
        ]
        if !c.lieuExactAffiche.isEmpty { lignes.append("Dernier lieu connu : \(c.lieuExactAffiche)") }
        if let url = c.urlOfficielle { lignes.append("Lien de suivi : \(url.absoluteString)") }
        lignes += ["", "Pouvez-vous vérifier l’acheminement et m’indiquer la marche à suivre ?", "", "Cordialement"]
        return lignes.joined(separator: "\n")
    }

    private func ouvrirDansPlans(_ c: Colis, mode: ModeTrajet = .pied) {
        guard let coord = c.coordonneeActuelle else { return }
        KargoLocationManager.ouvrirDansPlans(coord: coord, nom: c.lieuExactAffiche, mode: mode)
    }

    private func chargerDistanceEtETA(vers coord: CLLocationCoordinate2D) async {
        locationManager.rafraichirSiAutorise()
        guard locationManager.estAutorise, locationManager.dernierePosition != nil else { return }
        if let cached = locationManager.estimationEnCache(vers: coord) {
            trajetEstimation = cached
            return
        }
        calculEtaEnCours = true
        defer { calculEtaEnCours = false }
        trajetEstimation = await locationManager.calculerETA(vers: coord)
    }

    private func compteAReboursRetrait(_ deadline: Date) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: deadline)).day ?? 0
        if days < 0 { return "Délai dépassé" }
        if days == 0 { return "Dernier jour !" }
        if days == 1 { return "Demain" }
        return "Dans \(days) jours"
    }

    private func urlPortailPOD(pour c: Colis) -> URL? {
        if let u = c.photoTransporteur?.urlPortailValide { return u }
        if let raw = DirectTrackingEngine.lienPreuveOfficielle(carrierId: c.transporteurId, numero: c.numeroSuivi),
           let u = URL(string: raw) {
            return u
        }
        return c.urlOfficielle
    }

    @ViewBuilder
    private func contenu(_ c: Colis) -> some View {
        let estRelaisBanner = c.estDisponibleRetrait
            || (c.estEnPointRelais && (c.statutEffectif == .outForDelivery || c.aUnCodeRetrait || c.dateLimiteRetrait != nil))

        ScrollView {
            VStack(spacing: 16) {
                // Priorité retrait : PIN, QR, adresse et échéance.
                if estRelaisBanner {
                    coffreFortRetrait(c)
                }

                carteProchaineEtape(c)

                // Historique puis preuves : ordre demandé pour la fiche.
                carteCarteDetaillee(c)
                cartePreuvesEtRetours(c)

                // Les informations secondaires restent repliées par défaut.
                DisclosureGroup(isExpanded: $detailsSecondairesOuverts) {
                    VStack(spacing: 16) {
                        carteStatutBoardingPass(c)
                        if c.estActif && c.afficheSuiviLivreur && (c.suiviLivreur?.aInfosUtiles == true || c.statutEffectif == .outForDelivery) {
                            carteSuiviLivreurContenu(c)
                        }
                        if c.affichePredictionLivraison { carteIA(c) }
                        barreActionsRapides(c)
                        carteNumeroSuivi(c)
                        if c.estDansFenetreRetractation, let limite = c.dateLimiteRetractation, let jours = c.joursRestantsRetractation {
                            carteRetractation(c, limite: limite, jours: jours)
                        }
                    }
                    .padding(.top, 10)
                } label: {
                    Label("Autres informations", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .background(KargoPalette.surfaceSubtile, in: .rect(cornerRadius: KargoRayon.primaire, style: .continuous))

            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .kargoMargeBasTabBar()
        .scrollEdgeEffectStyle(.soft, for: .top)
        .toolbarBackground(.bar, for: .navigationBar)
        .toolbarBackgroundVisibility(.automatic, for: .navigationBar)
        .navigationTitle(c.transporteur.nom)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                    NotificationCenter.default.post(name: .kargoReturnHome, object: nil)
                } label: {
                    Label("Accueil", systemImage: "chevron.left")
                }
                .accessibilityLabel("Retour à l’accueil")
            }
        }
        .refreshable {
            KargoHaptics.impact(.light)
            await store.rafraichir(colisId: c.id, force: true)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    afficherEdition = true
                } label: {
                    Image(systemName: "pencil")
                }
                .accessibilityLabel("Modifier")
            }
            ToolbarItem(placement: .primaryAction) {
                menuActionsToolbar(c)
            }
        }
        .sheet(isPresented: $afficherSafari) {
            if let url = c.urlOfficielle {
                SafariView(url: url).ignoresSafeArea()
            }
        }
        .sheet(isPresented: $afficherSuiviLiveSafari) {
            if let url = c.urlSuiviLivreurOfficiel ?? c.urlOfficielle {
                SafariView(url: url).ignoresSafeArea()
            }
        }
        .sheet(isPresented: $afficherPortailPODSafari) {
            if let url = urlPortailPOD(pour: c) {
                SafariView(url: url).ignoresSafeArea()
            }
        }
        .sheet(isPresented: $afficherEdition) {
            ColisEditSheet(colis: c)
        }
        .sheet(isPresented: $afficherGuichet) {
            GuichetPassView(colis: c)
        }
        .sheet(isPresented: $afficherCreerRetour) {
            AjouterColisView(
                nomInitial: "Retour — \(c.nom)",
                marchandInitial: c.marchand,
                estRetourInitial: true,
                colisOrigineIdInitial: c.id
            )
        }
        .sheet(isPresented: Binding(
            get: { zoomActif != nil },
            set: { if !$0 { zoomActif = nil } }
        )) {
            if zoomActif == .transporteur, let img = podImage {
                let pod = c.photoTransporteur
                let dateTexte = pod?.dateCapture?.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated).hour().minute())
                let sousTitre = [pod?.source ?? c.transporteur.nom, dateTexte].compactMap { $0 }.joined(separator: " · ")
                PreuvePhotoZoomSheet(
                    image: img,
                    titre: "Photo du transporteur",
                    sousTitre: sousTitre,
                    legende: pod?.legende,
                    urlPortailOfficiel: urlPortailPOD(pour: c)
                )
            } else if zoomActif == .personnelle, let img = preuveImage {
                PreuvePhotoZoomSheet(
                    image: img,
                    titre: c.typePreuveAffiche.libelle,
                    sousTitre: "\(c.nom) · \(c.transporteur.nom)"
                )
            }
        }
        .alert("Coller un lien photo transporteur", isPresented: $afficherAlertLienPOD) {
            TextField("https://…", text: $lienPODSaisi)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Enregistrer") {
                let brut = lienPODSaisi.trimmingCharacters(in: .whitespacesAndNewlines)
                lienPODSaisi = ""
                guard !brut.isEmpty else { return }
                Task {
                    chargementPOD = true
                    _ = await store.enregistrerPhotoTransporteurDepuisURL(colisId: c.id, urlRaw: brut)
                    chargementPOD = false
                }
            }
            Button("Annuler", role: .cancel) {
                lienPODSaisi = ""
            }
        } message: {
            Text("Colle le lien HTTPS vers la photo de livraison ou la page de preuve du transporteur. Kargo la mettra en cache hors-ligne si possible.")
        }
        .task(id: "\(c.id)-\(c.statutEffectif.rawValue)") {
            typePreuveSelectionne = c.typePreuveAffiche == .photoTransporteur ? .photoPersonnelle : c.typePreuveAffiche
            guard c.afficheSuiviLivreur, !c.estDemo, !KargoAnim.estEnTestUI else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(90))
                guard !Task.isCancelled else { break }
                _ = await store.rafraichir(colisId: c.id, force: true)
            }
        }
        .task(id: "\(c.preuveDepotFichier ?? "")-\(store.preuvesRevision)") {
            await store.assurerPreuveLocale(pour: c.preuveDepotFichier)
            preuveImage = await PreuveDepotStorage.chargerAsync(nomFichier: c.preuveDepotFichier)
        }
        .task(id: "\(c.photoTransporteur?.fichierLocal ?? "")-\(c.photoTransporteur?.urlDistante ?? "")-\(store.preuvesRevision)") {
            if let pod = c.photoTransporteur {
                if !pod.aFichierLocal, pod.urlImageValide != nil {
                    chargementPOD = true
                    await store.assurerPhotoTransporteurLocale(colisId: c.id)
                    chargementPOD = false
                }
                let fichier = store.colis.first(where: { $0.id == c.id })?.photoTransporteur?.fichierLocal ?? pod.fichierLocal
                podImage = await PreuveDepotStorage.chargerAsync(nomFichier: fichier)
            } else {
                podImage = nil
            }
        }
        .navigationDestination(item: $ouvrirColisLieId) { linkedId in
            ColisDetailView(colisId: linkedId)
        }
        .onChange(of: preuveSelection) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    let typeChoisi = typePreuveSelectionne == .photoTransporteur ? .photoPersonnelle : typePreuveSelectionne
                    await store.enregistrerPreuveDepotAsync(colisId: c.id, data: data, type: typeChoisi)
                }
                preuveSelection = nil
            }
        }
        .alert("Confirmer le retrait ?", isPresented: $confirmerRetrait) {
            Button("J’ai récupéré mon colis", role: .destructive) {
                store.marquerCommeRetire(c.id)
                dismiss()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le colis sera marqué comme retiré puis déplacé dans Archives. Tu pourras le restaurer depuis cet onglet.")
        }
        .confirmationDialog(
            "Supprimer ce colis ?",
            isPresented: $confirmerSuppression,
            titleVisibility: .visible
        ) {
            Button("Supprimer définitivement", role: .destructive) {
                store.supprimer(c.id)
                dismiss()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("« \(c.nom) » et ses preuves locales seront retirés de Kargo.")
        }
    }

    // MARK: - 1. En-tête MapKit conditionnel

    @ViewBuilder
    private func carteMapKitEnTete(_ c: Colis, coord: CLLocationCoordinate2D) -> some View {
        let route = c.itineraire
        let coordLivreur: CLLocationCoordinate2D? = {
            guard c.afficheSuiviLivreur, let suivi = c.suiviLivreur,
                  let coord = suivi.coordonnee, let date = suivi.dernierePositionDate else { return nil }
            let age = Date().timeIntervalSince(date)
            return age >= 0 && age <= 20 * 60 ? coord : nil
        }()
        let estRelaisPin = c.coordonneePointRelais != nil && (c.statutEffectif == .outForDelivery || c.aUnCodeRetrait)

        Map(position: $positionCarte, interactionModes: [.pan, .zoom]) {
            if route.count >= 2 {
                MapPolyline(coordinates: route)
                    .stroke(
                        (c.statutEffectif == .exception ? KargoPalette.carmin : KargoPalette.encre).opacity(0.85),
                        style: StrokeStyle(lineWidth: 3.0, lineCap: .round, lineJoin: .round, dash: [6, 5])
                    )
            }
            ForEach(Array(route.enumerated()), id: \.offset) { idx, pt in
                if idx < route.count - 1 {
                    Annotation("", coordinate: pt) {
                        Circle()
                            .fill(KargoPalette.encre.opacity(0.82))
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(KargoPalette.encreInverse, lineWidth: 1.8))
                    }
                }
            }
            let colisCoord = coord
            if true {
                Annotation("", coordinate: colisCoord, anchor: .bottom) {
                    ZStack {
                        Circle()
                            .fill(KargoPalette.encre.opacity(0.18))
                            .frame(width: 48, height: 48)
                        Circle()
                            .fill(c.statutEffectif == .exception ? KargoPalette.carmin : KargoPalette.encre)
                            .frame(width: 32, height: 32)
                            .overlay(Circle().stroke(KargoPalette.encreInverse, lineWidth: 2.5))
                        Image(systemName: estRelaisPin ? "lock.open.fill" : c.symboleVehiculeCarte)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(KargoPalette.encreInverse)
                    }
                }
            }
            if let drvCoord = coordLivreur {
                Annotation("Livreur", coordinate: drvCoord, anchor: .center) {
                    ZStack {
                        Circle()
                            .fill(KargoPalette.accent.opacity(0.24))
                            .frame(width: 46, height: 46)
                        Circle()
                            .fill(KargoPalette.accent)
                            .frame(width: 30, height: 30)
                            .overlay(Circle().stroke(.white, lineWidth: 2.5))
                        Image(systemName: "box.truck.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(KargoPalette.encreInverse)
                    }
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
        .frame(height: 224)
        .clipShape(.rect(cornerRadius: KargoRayon.primaire, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: KargoRayon.primaire, style: .continuous)
                .strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.7)
        )
        .overlay(alignment: .topTrailing) {
            Button {
                KargoHaptics.impact(.light)
                let spanVal: Double = (c.coordonneePointRelais != nil || c.statutEffectif == .outForDelivery) ? 0.008 : 0.08
                withAnimation(.snappy) {
                    positionCarte = .region(MKCoordinateRegion(
                        center: coord,
                        span: MKCoordinateSpan(latitudeDelta: spanVal, longitudeDelta: spanVal)
                    ))
                }
            } label: {
                Image(systemName: "scope")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(.plain)
            .kargoGlassCapsule(interactive: true)
            .accessibilityLabel("Centrer précisément")
            .padding(12)
        }
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 7) {
                Image(systemName: estRelaisPin ? "mappin.circle.fill" : "location.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(estRelaisPin ? KargoPalette.accent : c.statutEffectif.couleur)
                Text(c.lieuExactAffiche)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let est = trajetEstimation {
                    Text("· \(est.resumeComplet)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .kargoGlassCapsule(interactive: false)
            .padding(12)
        }
        .task(id: "\(c.etapes.count)-\(c.pickupLat ?? 0)-\(c.pickupLon ?? 0)") {
            ajusterCamera(route: route, current: coord, exactRelay: c.coordonneePointRelais != nil)
            await chargerDistanceEtETA(vers: coord)
        }
        .task(id: locationManager.dernierePosition?.coordinate.latitude ?? 0) {
            await chargerDistanceEtETA(vers: coord)
        }
    }

    // MARK: - 2. Carte Statut Boarding-Pass

    @ViewBuilder
    private func carteStatutBoardingPass(_ c: Colis) -> some View {
        let couleurTransporteur = KargoPalette.couleurTransporteur(c.transporteurId, fallback: c.statutEffectif.couleur)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                KargoCarrierMonogram(
                    transporteur: c.transporteur,
                    couleurAccent: couleurTransporteur,
                    taille: 46,
                    estLive: c.statutEffectif == .outForDelivery
                )
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .center, spacing: 8) {
                        Text(c.marchand.isEmpty || c.marchand.lowercased() == c.transporteur.nom.lowercased() ? c.transporteur.nom : "\(c.transporteur.nom) · \(c.marchand)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .layoutPriority(1)
                        Spacer(minLength: 4)
                        StatutBadge(statut: c.statutEffectif, compact: true)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    Text(c.nom)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            BoardingPassDivider(couleur: couleurTransporteur.opacity(0.26), margeHorizontale: 0)

            KargoRouteRail(colis: c)

            HStack(alignment: .firstTextBaseline) {
                if c.estDisponibleRetrait {
                    Label("À retirer au point relais", systemImage: "shippingbox.and.arrow.down.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(c.statutEffectif.couleur)
                } else if let countdown = c.compteAReboursETA {
                    Label(countdown, systemImage: "clock.fill")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(c.statutEffectif.couleur)
                } else if let duree = c.dureeDepuisExpedition {
                    Label(duree, systemImage: "calendar")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(pourcentage(c.progression)) %")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                if let duree = c.dureeDepuisExpedition {
                    Image(systemName: "shippingbox")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(duree)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let dateEvenement = c.dateDernierEvenement {
                    Text("Dernier événement · \(dateEvenement.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: "fr_FR"))))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                } else {
                    Text("Dernière consultation · \(c.derniereMaj.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: "fr_FR"))))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            if c.donneesAnciennes {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(KargoPalette.ambre)
                    Text("Dernières données locales affichées — actualisation directe indisponible pour l'instant.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if Date().timeIntervalSince(c.dateDernierEvenement ?? c.derniereMaj) >= 72 * 3600 {
                    ShareLink(item: texteReclamation(c)) {
                        Label("Préparer une réclamation", systemImage: "doc.text")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .accessibilityHint("Prépare un message avec le transporteur, le numéro de suivi et le dernier événement connu.")
                }
            }
        }
        .padding(18)
        .kargoContentCard(cornerRadius: KargoRayon.primaire)
    }

    // MARK: - Prochaine étape / alerte compacte

    @ViewBuilder
    private func carteProchaineEtape(_ c: Colis) -> some View {
        let derniereEtape = c.etapes.sorted { $0.date > $1.date }.first
        let texte = [derniereEtape?.titre, derniereEtape?.detail, derniereEtape?.lieu]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        let normalise = texte.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        let estDouane = normalise.contains("douane") || normalise.contains("customs")
        let estRelais = c.estEnPointRelais || c.aUnCodeRetrait || normalise.contains("relais") || normalise.contains("pickup")
        let creneau = c.suiviLivreur?.creneau?.trimmingCharacters(in: .whitespacesAndNewlines)
        let titre = c.statutEffectif == .exception ? "Alerte à traiter" : (estDouane ? "Étape douanière" : (estRelais ? "Retrait en relais" : (creneau?.isEmpty == false ? "Créneau de livraison" : "Prochaine étape")))
        let detail = c.statutEffectif == .exception ? (texte.isEmpty ? "Une anomalie a été signalée par le transporteur." : texte)
            : (estDouane || estRelais ? (texte.isEmpty ? c.lieuExactAffiche : texte)
                : (creneau?.isEmpty == false ? creneau! : (c.compteAReboursETA ?? c.etaTexte ?? "En attente de la prochaine mise à jour")))
        let accent = c.statutEffectif == .exception ? KargoPalette.carmin : KargoPalette.accent

        HStack(alignment: .top, spacing: 11) {
            Image(systemName: c.statutEffectif == .exception ? "exclamationmark.triangle.fill" : (estDouane ? "globe.europe.africa.fill" : (estRelais ? "mappin.and.ellipse" : "clock.fill")))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 32, height: 32)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(titre).font(.caption.weight(.bold)).foregroundStyle(.primary)
                Text(detail).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let deadline = c.dateLimiteRetrait, estRelais {
                Text(compteAReboursRetrait(deadline))
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(KargoPalette.ambre)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(KargoPalette.surfaceSubtile, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(alignment: .leading) {
            Capsule().fill(accent.opacity(0.8)).frame(width: 3).padding(.vertical, 9)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - 3. Coffre-fort Retrait (PIN + QR Code CoreImage)

    @ViewBuilder
    private func coffreFortRetrait(_ c: Colis) -> some View {
        let valeurQR = (c.codeRetrait?.isEmpty == false ? c.codeRetrait! : c.numeroSuivi)

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Coffre-fort Retrait", systemImage: "lock.shield.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(KargoPalette.accent)
                Spacer()
                if let deadline = c.dateLimiteRetrait {
                    Label(
                        compteAReboursRetrait(deadline),
                        systemImage: c.rappelRetraitActif ? "bell.badge.fill" : "calendar"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KargoPalette.ambre)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(KargoPalette.ambre.opacity(0.14), in: .capsule)
                }
            }

            // Bloc PIN + QR Code côte à côte
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    if let pin = c.codeRetrait, !pin.isEmpty {
                        HStack(spacing: 6) {
                            Text("CODE PIN")
                                .font(.caption2.weight(.bold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)
                            Button {
                                KargoHaptics.selection()
                                withAnimation(.snappy) { pinMasque.toggle() }
                            } label: {
                                Image(systemName: pinMasque ? "eye" : "eye.slash")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(pinMasque ? "Afficher le code PIN" : "Masquer le code PIN")
                        }

                        Text(pinMasque ? String(repeating: "•", count: max(4, pin.count)) : pin)
                            .font(.system(.title, design: .monospaced, weight: .bold))
                            .textSelection(.enabled)
                            .foregroundStyle(.primary)

                        Button {
                            UIPasteboard.general.string = pin
                            copiePinOk = true
                            KargoHaptics.success()
                            store.afficherBandeau("Code de retrait copié !")
                            Task {
                                try? await Task.sleep(for: .seconds(1.5))
                                copiePinOk = false
                            }
                        } label: {
                            Label(copiePinOk ? "Copié" : "Copier le PIN", systemImage: copiePinOk ? "checkmark" : "doc.on.doc")
                                .font(.caption.weight(.semibold))
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                    } else {
                        Text("PASS GUICHET")
                            .font(.caption2.weight(.bold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                        Text("Scanne ce QR code au comptoir ou ouvre le mode guichet luminosité max.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    KargoHaptics.impact(.light)
                    afficherGuichet = true
                } label: {
                    KargoQRCodeView(valeur: valeurQR, taille: 86)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Ouvre le pass guichet plein écran")
            }
            .padding(14)
            .background(KargoPalette.surfaceSubtile, in: .rect(cornerRadius: KargoRayon.secondaire, style: .continuous))

            if let relais = c.noteRelais, !relais.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KargoPalette.accent)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(relais)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        if let deadline = c.dateLimiteRetrait {
                            Text("À retirer avant le \(deadline.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide).day().month(.wide)))")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(deadline.timeIntervalSinceNow <= 48 * 3600 ? KargoPalette.ambre : .secondary)
                        }
                    }
                    Spacer()
                }
            }

            if let coord = c.coordonneeActuelle {
                HStack(spacing: 8) {
                    if let est = trajetEstimation {
                        Label(est.resumeComplet, systemImage: "location.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KargoPalette.accent)
                            .lineLimit(2)
                    } else if let dist = locationManager.distanceFormatee(vers: coord) {
                        Label(calculEtaEnCours ? "\(dist) · calcul des durées…" : dist, systemImage: "location.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KargoPalette.accent)
                    } else if locationManager.enLocalisation || calculEtaEnCours {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Calcul de la distance…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Button {
                            KargoHaptics.impact(.light)
                            locationManager.demanderEtLocaliser()
                        } label: {
                            Label("Calculer la distance", systemImage: "location.circle")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderless)
                    }
                    Spacer()
                }
            }

            if c.estDisponibleRetrait {
                Button { confirmerRetrait = true } label: {
                    Label("J’ai récupéré mon colis", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(red: 0.035, green: 0.055, blue: 0.09))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.white, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Confirme le retrait et archive ce colis.")
            }

            HStack(spacing: 10) {
                if c.coordonneeActuelle != nil {
                    Menu {
                        Button { ouvrirDansPlans(c, mode: .pied) } label: {
                            Label("À pied", systemImage: "figure.walk")
                        }
                        Button { ouvrirDansPlans(c, mode: .voiture) } label: {
                            Label("En voiture", systemImage: "car.fill")
                        }
                    } label: {
                        Label("Itinéraire", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.glass)
                }

                Button {
                    KargoHaptics.impact(.light)
                    afficherGuichet = true
                } label: {
                    Label("Pass guichet", systemImage: "qrcode")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
            }
        }
        .padding(18)
        .kargoContentCard(cornerRadius: KargoRayon.primaire)
    }

    // MARK: - 5. Galerie Preuves (POD Transporteur vs Preuve personnelle) & Retours

    @ViewBuilder
    private func cartePreuvesEtRetours(_ c: Colis) -> some View {
        let retoursLies = c.estRetour ? [] : store.retoursLies(pour: c.id)
        let origine = c.estRetour ? store.colisOrigine(pour: c) : nil
        let pod = c.photoTransporteur
        let portailPOD = urlPortailPOD(pour: c)

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Preuves de livraison", systemImage: "camera.viewfinder")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                Spacer()
                if pod?.aFichierLocal == true {
                    Label("Hors-ligne", systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(KargoPalette.emeraude)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(KargoPalette.surfaceSubtile, in: .capsule)
                }
            }

            // SOUS-BLOC A : Photo du transporteur (POD) — clairement distinguée
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "camera.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text("Photo du transporteur")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    if let source = pod?.source, !source.isEmpty {
                        Text(source)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if let img = podImage {
                    Button {
                        KargoHaptics.selection()
                        zoomActif = .transporteur
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity)
                                .frame(height: 196)
                                .clipShape(.rect(cornerRadius: KargoRayon.secondaire, style: .continuous))

                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    if let legende = pod?.legende, !legende.isEmpty {
                                        Text(legende)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                    }
                                    Text("Touche pour zoomer en plein écran")
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.84))
                                }
                                Spacer()
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(7)
                                    .background(.black.opacity(0.42), in: .circle)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(
                                LinearGradient(
                                    colors: [.clear, .black.opacity(0.68)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }
                        .clipShape(.rect(cornerRadius: KargoRayon.secondaire, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous)
                                .strokeBorder(KargoPalette.emeraude.opacity(0.28), lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(CartePressionStyle())
                    .accessibilityLabel("Ouvrir la photo du transporteur en plein écran")
                } else if chargementPOD {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Mise en cache hors-ligne de la photo transporteur…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(KargoPalette.surfaceSubtile, in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
                } else if pod?.urlImageValide != nil {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(KargoPalette.emeraude)
                        Text("Photo détectée chez le transporteur.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Enregistrer") {
                            Task {
                                chargementPOD = true
                                await store.assurerPhotoTransporteurLocale(colisId: c.id)
                                chargementPOD = false
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                    }
                    .padding(12)
                    .background(KargoPalette.surfaceSubtile, in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
                } else {
                    Text("Aucune photo transporteur encore reçue via suivi direct ou Gmail. Si \(c.transporteur.nom) protège sa photo par code postal, ouvre le portail officiel ci-dessous ou colle son lien.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Secours 1-tap portail officiel + collage manuel d'URL POD + suppression POD
                HStack(spacing: 8) {
                    if portailPOD != nil {
                        Button {
                            KargoHaptics.impact(.light)
                            afficherPortailPODSafari = true
                        } label: {
                            Label("Portail officiel", systemImage: "safari.fill")
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.glass)
                    }

                    Button {
                        KargoHaptics.selection()
                        if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                           clip.lowercased().hasPrefix("https://") {
                            lienPODSaisi = clip
                        } else {
                            lienPODSaisi = ""
                        }
                        afficherAlertLienPOD = true
                    } label: {
                        Label("Coller lien", systemImage: "link.badge.plus")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)

                    if pod?.aContenu == true {
                        Button(role: .destructive) {
                            store.supprimerPhotoTransporteur(colisId: c.id)
                            podImage = nil
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(KargoPalette.carmin)
                                .frame(width: 32, height: 32)
                        }
                        .buttonStyle(.plain)
                        .kargoGlassCapsule(interactive: true)
                        .accessibilityLabel("Supprimer la photo du transporteur")
                    }
                }
            }

            Divider()

            // SOUS-BLOC B : Preuve personnelle / Document officiel
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Label("Ma preuve personnelle", systemImage: "doc.text.image")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Picker("Type de preuve", selection: $typePreuveSelectionne) {
                        ForEach(TypePreuveColis.choixUtilisateur) { t in
                            Text(t.libelle).tag(t)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: typePreuveSelectionne) { _, newType in
                        if preuveImage != nil {
                            store.modifierTypePreuve(colisId: c.id, type: newType)
                        }
                    }
                }

                if let img = preuveImage {
                    HStack(spacing: 12) {
                        Button {
                            KargoHaptics.selection()
                            zoomActif = .personnelle
                        } label: {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 68, height: 68)
                                .clipShape(.rect(cornerRadius: KargoRayon.tuile, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 3) {
                            Label(c.typePreuveAffiche.libelle, systemImage: c.typePreuveAffiche.symbole)
                                .font(.subheadline.weight(.semibold))
                            Text("Touche la miniature pour zoomer")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            store.supprimerPreuveDepot(colisId: c.id)
                            preuveImage = nil
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(KargoPalette.carmin)
                                .frame(width: 34, height: 34)
                        }
                        .buttonStyle(.plain)
                        .kargoGlassCapsule(interactive: true)
                        .accessibilityLabel("Supprimer la preuve personnelle")
                    }
                }

                PhotosPicker(selection: $preuveSelection, matching: .images) {
                    Label(
                        preuveImage == nil ? "Joindre une preuve (photo / reçu)" : "Remplacer ma preuve",
                        systemImage: "photo.badge.plus"
                    )
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.glass)
            }

            if c.estRetour {
                Divider()
                VStack(alignment: .leading, spacing: 9) {
                    Label("Suivi du retour", systemImage: "arrow.uturn.left.circle.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(KargoPalette.indigo)
                    Label(c.statutRetour.libelle, systemImage: c.statutRetour.symbole)
                        .font(.subheadline.weight(.semibold))
                    if let limite = c.dateLimiteRenvoi {
                        LabeledContent("Date limite de renvoi", value: limite.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.wide).year()))
                    }
                    if let envoi = c.dateEnvoiRetour {
                        LabeledContent("Retour envoyé le", value: envoi.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.wide).year()))
                    }
                    if let remboursement = c.dateRemboursement {
                        LabeledContent("Remboursement", value: remboursement.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.wide).year()))
                    } else if c.statutRetour == .remboursementEnAttente {
                        Text("En attente de confirmation du remboursement par le vendeur.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let origine {
                        Button {
                            KargoHaptics.selection()
                            ouvrirColisLieId = origine.id
                        } label: {
                            Label("Colis d'origine · \(origine.nom)", systemImage: "shippingbox")
                                .font(.caption.weight(.medium))
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .padding(10)
                        .background(KargoPalette.surfaceSubtile, in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
                    }
                }
            }

            // SOUS-BLOC C : Colis d'origine / Retours liés
            if !c.estRetour && (origine != nil || !retoursLies.isEmpty || c.statutEffectif == .delivered || c.estDansFenetreRetractation) {
                Divider()
                if let origine {
                    Button {
                        KargoHaptics.selection()
                        ouvrirColisLieId = origine.id
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "shippingbox")
                                .foregroundStyle(KargoPalette.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Colis d'origine")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("\(origine.nom) · \(origine.marchand)")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(10)
                        .background(KargoPalette.surfaceSubtile, in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                ForEach(retoursLies) { ret in
                    Button {
                        KargoHaptics.selection()
                        ouvrirColisLieId = ret.id
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.uturn.left.circle.fill")
                                .foregroundStyle(KargoPalette.indigo)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ret.nom)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("\(ret.transporteur.nom) · \(ret.statut.libelle)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(10)
                        .background(KargoPalette.indigo.opacity(opaciteFondTeinte), in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if !c.estRetour && (c.statutEffectif == .delivered || c.estDansFenetreRetractation || !retoursLies.isEmpty) {
                    Button {
                        KargoHaptics.impact(.light)
                        afficherCreerRetour = true
                    } label: {
                        Label("Créer un retour", systemImage: "arrow.uturn.left.circle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .padding(18)
        .kargoContentCard(cornerRadius: KargoRayon.primaire)
    }

    // MARK: - 6. Comparatif ETA Transporteur vs Prédiction IA

    private func chargerIA(_ c: Colis, force: Bool = false) async {
        guard !chargementIA else { return }
        if !force, predictionIA == nil, let cache = PredictionIACache.charger(pour: c) {
            predictionIA = cache
            store.noterPrediction(cache, pour: c)
            return
        }
        chargementIA = true
        let p = await store.predictionIA(pour: c, force: force)
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            if let p { predictionIA = p }
            chargementIA = false
        }
    }

    @ViewBuilder
    private func carteIA(_ c: Colis) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("Estimation & Prédiction IA", systemImage: "sparkles")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(KargoPalette.accent)
                    .symbolEffect(.pulse, options: .repeating, isActive: chargementIA && !KargoAnim.estEnTestUI)
                Spacer()
                if let p = predictionIA {
                    Text(p.estGemini ? "Gemini · \(p.confiance) %" : "IA locale · \(p.confiance) %")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(KargoPalette.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(KargoPalette.accent.opacity(0.12), in: .capsule)
                }
                Button {
                    KargoHaptics.impact(.light)
                    Task { await chargerIA(c, force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .disabled(chargementIA)
                .accessibilityLabel("Actualiser la prédiction")
            }

            // Duo comparatif Transporteur vs Kargo IA
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("TRANSPORTEUR")
                        .font(.caption2.weight(.bold))
                        .tracking(0.5)
                        .foregroundStyle(.secondary)
                    Text(c.etaTexte ?? c.compteAReboursETA ?? "Non communiqué")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(KargoPalette.surfaceSubtile, in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("PRÉDICTION IA")
                        .font(.caption2.weight(.bold))
                        .tracking(0.5)
                        .foregroundStyle(KargoPalette.accent)
                    if let p = predictionIA {
                        Text(p.dateEstimeeIA)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                    } else if chargementIA {
                        Text("Analyse…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Indisponible")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(KargoPalette.accent.opacity(opaciteFondTeinte), in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
            }

            if let p = predictionIA {
                if !p.etapes.isEmpty || p.conseil != nil || p.historique != nil {
                    Button {
                        KargoHaptics.selection()
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) { detailIAOuvert.toggle() }
                    } label: {
                        Label(detailIAOuvert ? "Masquer le détail" : "Voir l'analyse IA", systemImage: detailIAOuvert ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                }
                if detailIAOuvert {
                    VStack(alignment: .leading, spacing: 10) {
                        if let impact = p.impactFetes, !impact.isEmpty {
                            Label(impact, systemImage: "gift")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(KargoPalette.ambre)
                        }
                        if !p.resume.isEmpty {
                            Text(p.resume)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(p.etapes) { e in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: e.statut == "fait" ? "checkmark.circle.fill" : (e.statut == "en_cours" ? "circle.dotted.circle" : "circle"))
                                    .foregroundStyle(e.statut == "a_venir" ? Color.secondary : KargoPalette.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(e.nom).font(.footnote.weight(.semibold))
                                        Spacer()
                                        Text(e.duree).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                    if !e.detail.isEmpty {
                                        Text(e.detail).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        if let conseil = p.conseil, !conseil.isEmpty {
                            Label(conseil, systemImage: "lightbulb")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let h = p.historique ?? HistoriquePredictionsIA.historique(transporteur: c.transporteur.nom), h.nbLivraisons > 0 {
                            Label(h.libelleCalibrage, systemImage: "scope")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
        .padding(16)
        .kargoContentCard(cornerRadius: KargoRayon.secondaire)
        .task(id: c.id) { await chargerIA(c) }
    }

    // MARK: - 7, 8, 9. Actions rapides, Numéro de suivi, Rétractation

    @ViewBuilder
    private func barreActionsRapides(_ c: Colis) -> some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                if c.estActif {
                    Button {
                        Task {
                            let msg = await liveManager.basculer(c)
                            store.afficherBandeau(msg)
                        }
                    } label: {
                        let epingle = liveManager.estEpingle(c)
                        Label(epingle ? "Désépingler" : "Live Activity", systemImage: epingle ? "pin.slash.fill" : "pin.fill")
                            .labelStyle(ActionRapideLabelStyle())
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .tint(liveManager.estEpingle(c) ? KargoPalette.carmin : KargoPalette.accent)
                }

                if c.urlOfficielle != nil {
                    Button {
                        KargoHaptics.impact(.light)
                        afficherSafari = true
                    } label: {
                        Label("Transporteur", systemImage: "safari.fill")
                            .labelStyle(ActionRapideLabelStyle())
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                }

                ShareLink(item: textePartage(c)) {
                    Label("Partager", systemImage: "square.and.arrow.up")
                        .labelStyle(ActionRapideLabelStyle())
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.roundedRectangle(radius: 14))

                if let etaDate = c.dateLivraisonPourCalendrier {
                    Button {
                        Task { await ajouterAuCalendrier(c, date: etaDate) }
                    } label: {
                        Label("Calendrier", systemImage: "calendar.badge.plus")
                            .labelStyle(ActionRapideLabelStyle())
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .disabled(ajoutCalendrierEnCours)
                }
            }
        }
    }

    private func carteNumeroSuivi(_ c: Colis) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("NUMÉRO DE SUIVI")
                        .font(.caption2.weight(.bold))
                        .tracking(0.5)
                        .foregroundStyle(.secondary)
                    Text(c.numeroSuivi)
                        .font(.body.monospaced().weight(.semibold))
                        .textSelection(.enabled)
                }
                Spacer()
                Button {
                    UIPasteboard.general.string = c.numeroSuivi
                    copieOk = true
                    KargoHaptics.success()
                    store.afficherBandeau("Numéro copié !")
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copieOk = false
                    }
                } label: {
                    Image(systemName: copieOk ? "checkmark" : "doc.on.doc")
                        .font(.body.weight(.semibold))
                        .frame(width: 36, height: 36)
                }
                .kargoGlassCapsule(interactive: true)
            }
            if let note = c.noteServeur, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .kargoContentCard(cornerRadius: KargoRayon.secondaire)
    }

    private func carteRetractation(_ c: Colis, limite: Date, jours: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Délai de rétractation", systemImage: "arrow.uturn.left.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(jours <= 3 ? KargoPalette.ambre : KargoPalette.accent)
                Spacer()
                Text(jours == 0 ? "Dernier jour" : "Encore \(jours) j")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(jours <= 3 ? KargoPalette.ambre : KargoPalette.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background((jours <= 3 ? KargoPalette.ambre : KargoPalette.accent).opacity(0.14), in: .capsule)
            }
            Text("Rétractation : \(jours == 0 ? "dernier jour" : "encore \(jours) jour\(jours > 1 ? "s" : "")") (jusqu'au \(limite.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.wide)))).")
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle(
                "Rappel 2 jours avant la fin",
                isOn: Binding(
                    get: { c.rappelRetractationActif },
                    set: { nouvelEtat in
                        Task { await store.basculerRappelRetractation(colisId: c.id, actif: nouvelEtat) }
                    }
                )
            )
            .font(.subheadline)
        }
        .padding(16)
        .kargoContentCard(cornerRadius: KargoRayon.secondaire)
    }

    // MARK: - 10. Timeline groupée par jour

    private func grouperParJour(_ etapes: [EtapeColis]) -> [GroupeJourEtapes] {
        let cal = Calendar.current
        var groupes: [GroupeJourEtapes] = []
        var courantCle: String?
        var courantTitre = ""
        var courantItems: [(Int, EtapeColis)] = []

        for (idx, ev) in etapes.enumerated() {
            let jour = cal.startOfDay(for: ev.date)
            let cle = String(Int(jour.timeIntervalSince1970))
            let titre: String
            if cal.isDateInToday(ev.date) {
                titre = "Aujourd'hui"
            } else if cal.isDateInYesterday(ev.date) {
                titre = "Hier"
            } else {
                titre = ev.date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.abbreviated).day().month(.wide)).capitalized
            }
            if cle != courantCle {
                if let cCle = courantCle, !courantItems.isEmpty {
                    groupes.append(GroupeJourEtapes(id: cCle, titre: courantTitre, items: courantItems))
                }
                courantCle = cle
                courantTitre = titre
                courantItems = [(idx, ev)]
            } else {
                courantItems.append((idx, ev))
            }
        }
        if let cCle = courantCle, !courantItems.isEmpty {
            groupes.append(GroupeJourEtapes(id: cCle, titre: courantTitre, items: courantItems))
        }
        return groupes
    }

    @ViewBuilder
    private func carteCarteDetaillee(_ c: Colis) -> some View {
        let coordGPS: CLLocationCoordinate2D? = {
            guard c.afficheSuiviLivreur, let suivi = c.suiviLivreur,
                  let coord = suivi.coordonnee, let date = suivi.dernierePositionDate else { return nil }
            let age = Date().timeIntervalSince(date)
            return age >= 0 && age <= 20 * 60 ? coord : nil
        }()
        let dernierEvenement = c.etapes.sorted { $0.date > $1.date }.first
        let coordScan = c.etapes.sorted { $0.date > $1.date }
            .first(where: { $0.coordonnee != nil })?.coordonnee
        let coord = (c.estDisponibleRetrait ? c.coordonneePointRelais : nil)
            ?? coordGPS ?? c.coordonneeActuelle ?? coordScan ?? c.coordonneePointRelais

        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Carte détaillée").font(.headline)
                    Text("Position et progression confirmées par le transporteur")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                StatutBadge(statut: c.statutEffectif, compact: true, surCarte: true)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if let coord {
                carteMapKitEnTete(c, coord: coord)
            } else {
                VStack(spacing: 7) {
                    Image(systemName: "map").font(.title2).foregroundStyle(.secondary)
                    Text("Position non communiquée").font(.subheadline.weight(.semibold))
                    Text("La carte apparaîtra dès qu’un événement du transporteur fournira une position exploitable.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(KargoPalette.surfaceSubtile, in: .rect(cornerRadius: KargoRayon.secondaire, style: .continuous))
            }

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "location.fill").foregroundStyle(KargoPalette.encre)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dernier lieu connu").font(.caption).foregroundStyle(.secondary)
                    Text(c.lieuExactAffiche.isEmpty ? "Lieu non communiqué" : c.lieuExactAffiche)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if let dernierEvenement {
                Rectangle()
                    .fill(LinearGradient(
                        colors: [.clear, KargoPalette.bordureSubtile.opacity(0.62), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    ))
                    .frame(height: 0.7)
                    .padding(.horizontal, 8)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "clock").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Dernière mise à jour").font(.caption).foregroundStyle(.secondary)
                        Text(dernierEvenement.titre)
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(dernierEvenement.date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.wide).year().hour().minute()))
                            .font(.caption2).foregroundStyle(.secondary)
                        if !dernierEvenement.detail.isEmpty && dernierEvenement.detail != dernierEvenement.titre {
                            Text(dernierEvenement.detail).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "shippingbox").foregroundStyle(.secondary)
                Text(c.transporteur.nom).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                if let eta = c.suiviLivreur?.creneau ?? c.etaTexte, !eta.isEmpty {
                    Label(eta, systemImage: "clock")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
            }

            DisclosureGroup(isExpanded: $historiqueComplet) {
                let evenements = c.etapes.sorted { $0.date > $1.date }
                VStack(alignment: .leading, spacing: 12) {
                    let visibles = historiqueComplet ? evenements : Array(evenements.prefix(4))
                    let groupes = grouperParJour(visibles)
                    ForEach(groupes) { groupe in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(groupe.titre).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 9).padding(.vertical, 3)
                                .background(KargoPalette.surfaceSubtile, in: .capsule)
                            ForEach(groupe.items, id: \.etape.id) { item in
                                ligneEtapeHistorique(item.etape, idx: item.indexGlobal, totalVisibles: visibles.count, estColisActif: c.statutEffectif != .delivered)
                            }
                        }
                    }
                }
                .padding(.top, 10)
            } label: {
                Label(historiqueComplet ? "Masquer l’historique" : "Voir l’historique complet", systemImage: "clock.arrow.circlepath")
                    .font(.footnote.weight(.semibold))
            }
            .tint(KargoPalette.accent)
        }
        .padding(18)
        .kargoHeroCard(
            tint: KargoPalette.couleurTransporteur(c.transporteurId, fallback: c.statutEffectif.couleur),
            cornerRadius: KargoRayon.primaire
        )
    }

    @ViewBuilder
    private func ligneEtapeHistorique(_ ev: EtapeColis, idx: Int, totalVisibles: Int, estColisActif: Bool) -> some View {
        let isTransfer = ev.estTransfert == true
        let sourceTexte = ev.source?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let heureTexte = ev.date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).hour().minute())

        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(idx == 0 ? ev.statut.couleur : ev.statut.couleur.opacity(0.16))
                        .frame(width: 24, height: 24)
                    Image(systemName: ev.statut.symbole)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(idx == 0 ? .white : ev.statut.couleur)
                        .symbolEffect(.pulse.byLayer, options: .repeating.speed(0.5), isActive: idx == 0 && estColisActif && !reduceMotionDetail && !KargoAnim.estEnTestUI)
                }
                if idx < totalVisibles - 1 {
                    Rectangle()
                        .fill(.quaternary)
                        .frame(width: 1.5)
                        .frame(minHeight: 28)
                }
            }
            .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(ev.titre)
                        .font(.subheadline.weight(idx == 0 ? .semibold : .medium))
                        .foregroundStyle(idx == 0 ? .primary : .secondary)
                    Spacer()
                    Text(heureTexte)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                if !ev.detail.isEmpty && ev.detail != ev.titre {
                    Text(ev.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !ev.lieu.isEmpty {
                    Label(ev.lieu, systemImage: "mappin")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(idx == 0 ? ev.statut.couleur : .secondary)
                }
                if isTransfer || !sourceTexte.isEmpty {
                    HStack(spacing: 6) {
                        if isTransfer {
                            Text("Relais transporteur")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(KargoPalette.indigo)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(KargoPalette.indigo.opacity(0.14), in: .capsule)
                        }
                        if !sourceTexte.isEmpty {
                            Text(DirectTrackingEngine.libelleSource(sourceTexte))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Suivi livreur en direct & Menu toolbar

    @ViewBuilder
    private func carteSuiviLivreurContenu(_ c: Colis) -> some View {
        let drv = c.suiviLivreur
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(KargoPalette.emeraude)
                        .frame(width: 8, height: 8)
                    Text("Suivi livreur en direct")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(KargoPalette.emeraude)
                }
                Spacer()
                if let src = drv?.source, !src.isEmpty {
                    Text(src)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if let drv, drv.aInfosUtiles {
                HStack(spacing: 12) {
                    if let stops = drv.arretsRestants {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ARRÊTS RESTANTS")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text("\(stops) arrêt\(stops > 1 ? "s" : "")")
                                .font(.headline.monospacedDigit())
                        }
                    }
                    if let creneau = drv.creneau, !creneau.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("CRÉNEAU")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(creneau)
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    Spacer()
                }
                if let maj = drv.dernierePositionDate, drv.coordonnee != nil {
                    Text("Position GPS du livreur reçue \(maj.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Locale(identifier: "fr_FR")))) · actualisation selon les possibilités d’iOS.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Position GPS temps réel accessible sur la carte officielle \(c.transporteur.nom) · actualisation selon les possibilités d’iOS.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Colis en cours de livraison. Kargo actualise les étapes lorsque l’application peut s’exécuter ; ouvre la carte officielle \(c.transporteur.nom) pour suivre le véhicule en direct.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                if c.urlSuiviLivreurOfficiel != nil || c.urlOfficielle != nil {
                    Button {
                        KargoHaptics.impact(.light)
                        afficherSuiviLiveSafari = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "location.fill")
                            Text("Carte livreur \(c.transporteur.nom)")
                                .lineLimit(1)
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                }

                Button {
                    KargoHaptics.impact(.light)
                    Task {
                        let ok = await store.rafraichir(colisId: c.id, force: true)
                        store.afficherBandeau(ok ? "Position actualisée." : "Aucune nouvelle position pour l'instant.")
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 40, height: 36)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Actualiser le suivi en direct")
            }
        }
        .padding(16)
        .kargoContentCard(cornerRadius: KargoRayon.primaire)
    }

    private func menuActionsToolbar(_ c: Colis) -> some View {
        Menu {
            Button {
                afficherEdition = true
            } label: {
                Label("Modifier / Code de retrait", systemImage: "pencil")
            }
            if c.coordonneeActuelle != nil {
                Menu {
                    Button { ouvrirDansPlans(c, mode: .pied) } label: {
                        Label("À pied", systemImage: "figure.walk")
                    }
                    Button { ouvrirDansPlans(c, mode: .voiture) } label: {
                        Label("En voiture", systemImage: "car.fill")
                    }
                } label: {
                    Label("Ouvrir dans Plans", systemImage: "map")
                }
            }
            if c.statutEffectif != .delivered {
                Button {
                    store.marquerCommeLivre(c.id)
                } label: {
                    Label("Marquer comme livré", systemImage: "checkmark.seal")
                }
            }
            Button {
                Task {
                    let ok = await store.rafraichir(colisId: c.id, force: true)
                    if ok { KargoHaptics.success() } else { KargoHaptics.error() }
                    store.afficherBandeau(ok ? "Colis actualisé." : (store.serveurPersonnelActive ? "Serveur injoignable." : "Suivi direct indisponible — consulte le portail transporteur."))
                }
            } label: {
                Label("Actualiser", systemImage: "arrow.clockwise")
            }
            Button {
                store.archiver(c.id, archive: !c.archive)
            } label: {
                Label(c.archive ? "Restaurer" : "Archiver", systemImage: c.archive ? "arrow.uturn.backward" : "archivebox")
            }
            Divider()
            Button(role: .destructive) {
                confirmerSuppression = true
            } label: {
                Label("Supprimer", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }

    private func ajouterAuCalendrier(_ c: Colis, date: Date) async {
        ajoutCalendrierEnCours = true
        defer { ajoutCalendrierEnCours = false }

        let eventStore = EKEventStore()
        do {
            let granted = try await eventStore.requestWriteOnlyAccessToEvents()
            guard granted else {
                store.afficherBandeau("Autorise le Calendrier dans Réglages iOS › Kargo.")
                return
            }
            let event = EKEvent(eventStore: eventStore)
            event.title = "Livraison · \(c.nom)"
            event.startDate = date
            event.endDate = Calendar.current.date(byAdding: .hour, value: 1, to: date) ?? date.addingTimeInterval(3600)
            event.notes = "\(c.transporteur.nom) — N° \(c.numeroSuivi)\n\(c.etaTexte ?? "")"
            event.calendar = eventStore.defaultCalendarForNewEvents
            try eventStore.save(event, span: .thisEvent)
            KargoHaptics.success()
            store.afficherBandeau("Événement ajouté au Calendrier Apple !")
        } catch {
            KargoHaptics.error()
            store.afficherBandeau("Impossible d'ajouter au calendrier : \(error.localizedDescription)")
        }
    }

    private func ajusterCamera(route: [CLLocationCoordinate2D], current: CLLocationCoordinate2D, exactRelay: Bool) {
        if route.count >= 2 && !exactRelay {
            let lats = route.map(\.latitude)
            let lons = route.map(\.longitude)
            guard let minLat = lats.min(), let maxLat = lats.max(),
                  let minLon = lons.min(), let maxLon = lons.max() else { return }
            let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
            let latDelta = min(max((maxLat - minLat) * 1.45, 0.2), 140)
            let lonDelta = min(max((maxLon - minLon) * 1.45, 0.2), 300)
            positionCarte = .region(MKCoordinateRegion(
                center: center,
                span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
            ))
        } else {
            let spanVal: Double = exactRelay ? 0.015 : 0.25
            positionCarte = .region(MKCoordinateRegion(
                center: current,
                span: MKCoordinateSpan(latitudeDelta: spanVal, longitudeDelta: spanVal)
            ))
        }
    }
}

/// Label compact des actions rapides : icône + libellé .caption2.
private struct ActionRapideLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 4) {
            configuration.icon
                .font(.body.weight(.semibold))
            configuration.title
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 56)
    }
}
