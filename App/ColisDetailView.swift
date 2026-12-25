import SwiftUI
import MapKit
import UIKit
import EventKit
import PhotosUI

struct ColisDetailView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotionDetail
    @Environment(\.colorScheme) private var colorScheme
    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let colisId: UUID

    @State private var afficherSafari = false
    @State private var afficherSuiviLiveSafari = false
    @State private var afficherEdition = false
    @State private var positionCarte: MapCameraPosition = .automatic
    @State private var copieOk = false
    @State private var copiePinOk = false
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
    @State private var afficherPreuvePleinEcran = false
    @State private var predictionIA: PredictionIA?
    @State private var chargementIA = false
    @State private var detailIAOuvert = false
    @State private var historiqueComplet = false
    @State private var preuveImage: UIImage?
    @State private var preuvePleinEcranImage: UIImage?
    @State private var confirmerSuppression = false

    private var colis: Colis? {
        store.colis.first { $0.id == colisId }
    }

    private var opaciteFondTeinte: Double {
        colorScheme == .dark ? 0.14 : 0.12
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
        // Tab bar Liquid Glass laissée native : la masquer ici la faisait disparaître/réapparaître au push et au swipe-back.
    }

    private func textePartage(_ c: Colis) -> String {
        var lignes: [String] = [
            "📦 \(c.nom)",
            "Transporteur : \(c.transporteur.nom)",
            "N° de suivi : \(c.numeroSuivi)",
            "Statut : \(c.statut.libelle) (\(pourcentage(c.progression)) %)",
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

    @ViewBuilder
    private func contenu(_ c: Colis) -> some View {
        let estRelaisBanner = c.aUnCodeRetrait || !(c.noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) || c.dateLimiteRetrait != nil || (c.statut == .outForDelivery && c.estEnPointRelais)

        ScrollView {
            VStack(spacing: 20) {
                // Carte principale statut & progression
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(c.nom)
                                .font(.title2.weight(.semibold))
                            Text("\(c.transporteur.nom) · \(c.marchand)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        StatutBadge(statut: c.statut)
                    }

                    BarreEtapes(statut: c.statut, progression: c.progression)

                    HStack {
                        if let countdown = c.compteAReboursETA {
                            Label(countdown, systemImage: "clock.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(c.statut.couleur)
                        } else if let duree = c.dureeDepuisExpedition {
                            Label(duree, systemImage: "calendar")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(pourcentage(c.progression)) %")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if let duree = c.dureeDepuisExpedition, c.compteAReboursETA != nil {
                        HStack(spacing: 6) {
                            Image(systemName: "shippingbox")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(duree)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("MàJ \(c.derniereMaj.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Locale(identifier: "fr_FR"))))")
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
                    }
                }
                .padding(18)
                .kargoGlassCard(cornerRadius: KargoRayon.primaire)

                // Bloc Suivi livreur en direct (honnête : jamais de GPS inventé)
                if c.estActif && (c.statut == .outForDelivery || (c.suiviLivreur?.aInfosUtiles == true)) {
                    carteSuiviLivreur(c)
                }

                // Bloc Point relais prioritaire : juste sous la carte statut
                if estRelaisBanner {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Point relais & retrait", systemImage: "lock.open.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Spacer()
                            if let deadline = c.dateLimiteRetrait {
                                Label(
                                    compteAReboursRetrait(deadline),
                                    systemImage: c.rappelRetraitActif ? "bell.badge.fill" : "calendar"
                                )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(KargoPalette.ambre)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(KargoPalette.ambre.opacity(0.14), in: .capsule)
                            }
                        }

                        if let pin = c.codeRetrait, !pin.isEmpty {
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("CODE DE RETRAIT")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Text(pin)
                                        .font(.title.bold().monospaced())
                                        .textSelection(.enabled)
                                        .foregroundStyle(.primary)
                                }
                                Spacer()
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
                                    Label(copiePinOk ? "Copié" : "Copier", systemImage: copiePinOk ? "checkmark" : "doc.on.doc")
                                        .font(.subheadline.weight(.semibold))
                                        .contentTransition(.symbolEffect(.replace))
                                }
                                .buttonStyle(.glassProminent)
                                .buttonBorderShape(.capsule)
                            }
                        }

                        if let relais = c.noteRelais, !relais.isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "mappin.and.ellipse")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(relais)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    if let deadline = c.dateLimiteRetrait {
                                        Text("À retirer avant le \(deadline.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide).day().month(.wide)))")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(deadline.timeIntervalSinceNow <= 48 * 3600 ? KargoPalette.ambre : .secondary)
                                    }
                                }
                                Spacer()
                            }
                        }

                        if let coord = c.coordonneeActuelle {
                            // Distance en direct & temps de trajet multi-modes
                            HStack(spacing: 8) {
                                if let est = trajetEstimation {
                                    Label(est.resumeComplet, systemImage: "location.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                        .lineLimit(2)
                                } else if let dist = locationManager.distanceFormatee(vers: coord) {
                                    Label(calculEtaEnCours ? "\(dist) · calcul des durées…" : dist, systemImage: "location.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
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
                            if let err = locationManager.erreurMessage {
                                HStack(spacing: 8) {
                                    Text(err)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Réessayer") {
                                        locationManager.demanderEtLocaliser()
                                    }
                                    .font(.caption2.weight(.semibold))
                                    .buttonStyle(.borderless)
                                }
                            }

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
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.glass)
                        }

                        Button {
                            KargoHaptics.impact(.light)
                            afficherGuichet = true
                        } label: {
                            Label("Présenter au guichet", systemImage: "qrcode")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.glassProminent)
                        .buttonBorderShape(.capsule)
                    }
                    .padding(18)
                    .kargoGlassCard(cornerRadius: KargoRayon.primaire)
                }

                // Mini-carte interactive haute précision
                if let coord = c.suiviLivreur?.coordonnee ?? c.coordonneeActuelle {
                    let route = c.itineraire
                    let coordLivreur = c.suiviLivreur?.coordonnee
                    let estRelaisPin = c.coordonneePointRelais != nil && (c.statut == .outForDelivery || c.aUnCodeRetrait)
                    Map(position: $positionCarte, interactionModes: [.pan, .zoom]) {
                        if route.count >= 2 {
                            MapPolyline(coordinates: route)
                                .stroke(c.statut.couleur, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round, dash: [8, 6]))
                        }
                        ForEach(Array(route.enumerated()), id: \.offset) { idx, pt in
                            if idx < route.count - 1 {
                                Annotation("", coordinate: pt) {
                                    Circle()
                                        .fill(Color.accentColor.opacity(0.9))
                                        .frame(width: 11, height: 11)
                                        .overlay(Circle().stroke(.white, lineWidth: 2))
                                }
                            }
                        }
                        if let colisCoord = c.coordonneeActuelle {
                            Annotation("", coordinate: colisCoord, anchor: .bottom) {
                                VStack(spacing: 3) {
                                    ZStack {
                                        Circle()
                                            .fill(c.statut.couleur.opacity(0.28))
                                            .frame(width: 48, height: 48)
                                        Circle()
                                            .fill(estRelaisPin ? Color.accentColor : c.statut.couleur)
                                            .frame(width: 32, height: 32)
                                            .overlay(Circle().stroke(.white, lineWidth: 2.5))
                                        Image(systemName: estRelaisPin ? "lock.open.fill" : c.transporteur.symbole)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                            }
                        }
                        if let drvCoord = coordLivreur {
                            Annotation("Livreur", coordinate: drvCoord, anchor: .center) {
                                ZStack {
                                    Circle()
                                        .fill(KargoPalette.emeraude.opacity(0.26))
                                        .frame(width: 46, height: 46)
                                    Circle()
                                        .fill(KargoPalette.emeraude)
                                        .frame(width: 30, height: 30)
                                        .overlay(Circle().stroke(.white, lineWidth: 2.5))
                                    Image(systemName: "box.truck.fill")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.white)
                                }
                            }
                        }
                    }
                    .frame(height: 210)
                    .clipShape(.rect(cornerRadius: KargoRayon.primaire, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        VStack(spacing: 8) {
                            Button {
                                KargoHaptics.impact(.light)
                                let spanVal: Double = (c.coordonneePointRelais != nil || c.statut == .outForDelivery) ? 0.008 : 0.08
                                withAnimation(.snappy) {
                                    positionCarte = .region(MKCoordinateRegion(
                                        center: coord,
                                        span: MKCoordinateSpan(latitudeDelta: spanVal, longitudeDelta: spanVal)
                                    ))
                                }
                            } label: {
                                Image(systemName: "scope")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 36, height: 36)
                            }
                            .kargoGlassCapsule(interactive: true)
                            .accessibilityLabel("Centrer précisément")

                        }
                        .padding(12)
                    }
                    .task(id: "\(c.etapes.count)-\(c.pickupLat ?? 0)-\(c.pickupLon ?? 0)") {
                        ajusterCamera(route: route, current: coord, exactRelay: c.coordonneePointRelais != nil)
                        await chargerDistanceEtETA(vers: coord)
                    }
                    .task(id: locationManager.dernierePosition?.coordinate.latitude ?? 0) {
                        await chargerDistanceEtETA(vers: coord)
                    }
                    if !estRelaisBanner {
                        Label(c.lieuExactAffiche, systemImage: "mappin.and.ellipse")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                }

                // Prédiction IA (Gemini)
                if c.estActif {
                    carteIA(c)
                }


                // Actions rapides 100 % verre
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
                            .tint(liveManager.estEpingle(c) ? KargoPalette.carmin : Color.accentColor)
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

                // Numéro de suivi & info
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Numéro de suivi")
                                .font(.caption.weight(.medium))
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
                .kargoGlassCard(cornerRadius: KargoRayon.secondaire)

                // Carte délai légal de rétractation (14 jours)
                if c.estDansFenetreRetractation, let limite = c.dateLimiteRetractation, let jours = c.joursRestantsRetractation {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Délai de rétractation", systemImage: "arrow.uturn.left.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(jours <= 3 ? KargoPalette.ambre : Color.accentColor)
                            Spacer()
                            Text(jours == 0 ? "Dernier jour" : "Encore \(jours) j")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(jours <= 3 ? KargoPalette.ambre : Color.accentColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background((jours <= 3 ? KargoPalette.ambre : Color.accentColor).opacity(0.14), in: .capsule)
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
                    .kargoGlassCard(cornerRadius: KargoRayon.secondaire)
                }

                // Carte Retour / Colis d'origine & preuve de dépôt
                let retoursLies = c.estRetour ? [] : store.retoursLies(pour: c.id)
                let origine = c.estRetour ? store.colisOrigine(pour: c) : nil
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(
                            c.estRetour ? "Colis retour & preuve" : "Preuves & retours",
                            systemImage: c.estRetour ? "arrow.uturn.left" : "doc.badge.plus"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KargoPalette.indigo)
                        Spacer()
                        if c.estRetour {
                            Text("Retour")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(KargoPalette.indigo)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(KargoPalette.indigo.opacity(0.14), in: .capsule)
                        }
                    }

                        if let origine {
                            Button {
                                KargoHaptics.selection()
                                ouvrirColisLieId = origine.id
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "shippingbox")
                                        .foregroundStyle(Color.accentColor)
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
                                .background(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.05), in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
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

                    if !c.estRetour && (c.statut == .delivered || c.estDansFenetreRetractation || !retoursLies.isEmpty) {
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

                    if let img = preuveImage {
                        HStack(spacing: 12) {
                            Button {
                                afficherPreuvePleinEcran = true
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
                                Text("Touche la photo pour l'agrandir")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                store.supprimerPreuveDepot(colisId: c.id)
                            } label: {
                                Image(systemName: "trash")
                                    .frame(width: 34, height: 34)
                            }
                            .kargoGlassCapsule(interactive: true)
                            .accessibilityLabel("Supprimer la preuve")
                        }
                    }

                    HStack(spacing: 8) {
                        Text("Catégorie")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("Type de preuve", selection: $typePreuveSelectionne) {
                            ForEach(TypePreuveColis.allCases) { t in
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

                    PhotosPicker(selection: $preuveSelection, matching: .images) {
                        Label(
                            preuveImage == nil ? "Joindre une preuve (photo / reçu)" : "Remplacer la preuve",
                            systemImage: "photo.badge.plus"
                        )
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.glass)
                }
                .padding(16)
                .kargoGlassCard(cornerRadius: KargoRayon.secondaire)

                // Timeline repliable : 3 dernières étapes par défaut
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Historique")
                            .font(.headline)
                        Spacer()
                        Text("\(c.etapes.count) étape(s)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    let ordonnees = c.etapes.sorted(by: { $0.date > $1.date })
                    let visibles = historiqueComplet ? ordonnees : Array(ordonnees.prefix(3))
                    ForEach(Array(visibles.enumerated()), id: \.element.id) { idx, ev in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(spacing: 4) {
                                ZStack {
                                    Circle()
                                        .fill(idx == 0 ? ev.statut.couleur : ev.statut.couleur.opacity(0.16))
                                        .frame(width: 24, height: 24)
                                    Image(systemName: ev.statut.symbole)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(idx == 0 ? .white : ev.statut.couleur)
                                        .symbolEffect(.pulse.byLayer, options: .repeating.speed(0.5), isActive: idx == 0 && c.statut != .delivered && !reduceMotionDetail && !KargoAnim.estEnTestUI)
                                }
                                if idx < visibles.count - 1 {
                                    Rectangle()
                                        .fill(.quaternary)
                                        .frame(width: 1.5)
                                        .frame(minHeight: 30)
                                }
                            }
                            .frame(width: 24)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(ev.titre)
                                        .font(.subheadline.weight(idx == 0 ? .semibold : .medium))
                                        .foregroundStyle(idx == 0 ? .primary : .secondary)
                                    Spacer()
                                    Text(ev.date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated).hour().minute()))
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
                                if ev.estTransfert || (ev.source != nil && !(ev.source?.isEmpty ?? true)) {
                                    HStack(spacing: 6) {
                                        if ev.estTransfert {
                                            Text("Relais transporteur")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(KargoPalette.indigo)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(KargoPalette.indigo.opacity(0.14), in: .capsule)
                                        }
                                        if let src = ev.source, !src.isEmpty {
                                            Text(DirectTrackingEngine.libelleSource(src))
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                }
                            }
                        }
                        .modifier(ApparitionCascade(index: idx, decalage: 6, pas: 0.04))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    .clipped()

                    if ordonnees.count > 3 {
                        Button {
                            KargoHaptics.selection()
                            withAnimation(KargoAnim.layout(reduceMotionDetail)) { historiqueComplet.toggle() }
                        } label: {
                            Label(historiqueComplet ? "Réduire l'historique" : "Voir tout l'historique (\(ordonnees.count))",
                                  systemImage: historiqueComplet ? "chevron.up" : "chevron.down")
                                .font(.footnote.weight(.medium))
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(18)
                .kargoGlassCard(cornerRadius: KargoRayon.primaire)
            }
            .padding(.horizontal)
            .padding(.top, 8)
        }
        .contentMargins(.bottom, 28, for: .scrollContent)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .toolbarBackground(.bar, for: .navigationBar)
        .toolbarBackgroundVisibility(.automatic, for: .navigationBar)
        .background(KargoGlassBackground())
        .navigationTitle(c.transporteur.nom)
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
                Menu {
                    Button {
                        afficherEdition = true
                    } label: {
                        Label("Modifier / Code de retrait", systemImage: "pencil")
                    }
                    if c.coordonneeActuelle != nil {
                        Menu {
                            Button {
                                ouvrirDansPlans(c, mode: .pied)
                            } label: {
                                Label("À pied", systemImage: "figure.walk")
                            }
                            Button {
                                ouvrirDansPlans(c, mode: .voiture)
                            } label: {
                                Label("En voiture", systemImage: "car.fill")
                            }
                        } label: {
                            Label("Ouvrir dans Plans", systemImage: "map")
                        }
                    }
                    if c.statut != .delivered {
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
        .task(id: "\(c.id)-\(c.statut.rawValue)") {
            typePreuveSelectionne = c.typePreuveAffiche
            guard c.statut == .outForDelivery, !c.estDemo, !KargoAnim.estEnTestUI else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(90))
                guard !Task.isCancelled else { break }
                _ = await store.rafraichir(colisId: c.id, force: true)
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
        .task(id: "\(c.preuveDepotFichier ?? "")-\(store.preuvesRevision)") {
            await store.assurerPreuveLocale(pour: c.preuveDepotFichier)
            let loaded = await PreuveDepotStorage.chargerAsync(nomFichier: c.preuveDepotFichier)
            preuveImage = loaded
            preuvePleinEcranImage = loaded
        }
        .sheet(isPresented: $afficherPreuvePleinEcran) {
            if let img = preuvePleinEcranImage ?? preuveImage {
                NavigationStack {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .padding()
                    }
                    .navigationTitle(c.typePreuveAffiche.libelle)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Fermer") { afficherPreuvePleinEcran = false }
                        }
                    }
                }
            }
        }
        .navigationDestination(item: $ouvrirColisLieId) { linkedId in
            ColisDetailView(colisId: linkedId)
        }
        .onChange(of: preuveSelection) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    await store.enregistrerPreuveDepotAsync(colisId: c.id, data: data, type: typePreuveSelectionne)
                }
                preuveSelection = nil
            }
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
            Text("« \(c.nom) » et sa preuve locale seront retirés de Kargo.")
        }
    }

    @ViewBuilder
    private func carteSuiviLivreur(_ c: Colis) -> some View {
        let drv = c.suiviLivreur
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(KargoPalette.emeraude)
                        .frame(width: 8, height: 8)
                    Text("Suivi livreur en direct")
                        .font(.subheadline.weight(.semibold))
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
                                .foregroundStyle(.primary)
                        }
                    }
                    if let creneau = drv.creneau, !creneau.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("CRÉNEAU")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(creneau)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                        }
                    }
                    Spacer()
                }
                if let maj = drv.dernierePositionDate, drv.coordonnee != nil {
                    Text("Position GPS du livreur reçue \(maj.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Locale(identifier: "fr_FR")))) · actualisation auto 90 s.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Position GPS temps réel accessible sur la carte officielle \(c.transporteur.nom) · actualisation auto des étapes toutes les 90 s.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Colis en cours de livraison. Kargo actualise automatiquement les étapes toutes les 90 s ; ouvre la carte officielle \(c.transporteur.nom) pour suivre le véhicule en direct.")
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
        .kargoGlassCard(cornerRadius: KargoRayon.primaire)
    }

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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("Prédiction IA", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .symbolEffect(.pulse, options: .repeating, isActive: chargementIA && !KargoAnim.estEnTestUI)
                Spacer()
                if let p = predictionIA {
                    Text(p.estGemini ? "Gemini · \(p.confiance) %" : "IA locale · \(p.confiance) %")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText(value: Double(p.confiance)))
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

            if let p = predictionIA {
                Text(p.dateEstimeeIA)
                    .font(.headline)
                    .contentTransition(.opacity)
                if detailIAOuvert, let impact = p.impactFetes, !impact.isEmpty {
                    Label(impact, systemImage: "gift")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(KargoPalette.ambre)
                        .lineLimit(2)
                }
                if detailIAOuvert, !p.resume.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(KargoPalette.indigo)
                            .fixedSize()
                        Text(p.resume)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
                }
                if !p.etapes.isEmpty || p.conseil != nil || p.historique != nil {
                    Button {
                        KargoHaptics.selection()
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) { detailIAOuvert.toggle() }
                    } label: {
                        Label(detailIAOuvert ? "Masquer le détail" : "Voir le détail des étapes", systemImage: detailIAOuvert ? "chevron.up" : "chevron.down")
                            .labelStyle(.titleAndIcon)
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                }
                if detailIAOuvert {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(p.etapes) { e in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: e.statut == "fait" ? "checkmark.circle.fill" : (e.statut == "en_cours" ? "circle.dotted.circle" : "circle"))
                                    .foregroundStyle(e.statut == "a_venir" ? Color.secondary : Color.accentColor)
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
                    .clipped()
                    .transition(.opacity)
                }
            } else if chargementIA {
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)).frame(width: 170, height: 18)
                    RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)).frame(height: 12)
                }
                .redacted(reason: .placeholder)
                .phaseAnimator(
                    (reduceMotionDetail || KargoAnim.estEnTestUI) ? [1.0] : [0.45, 1.0]
                ) { v, phase in v.opacity(phase) } animation: { _ in
                    (reduceMotionDetail || KargoAnim.estEnTestUI) ? nil : .easeInOut(duration: 0.9)
                }
            } else {
                Text("Prédiction indisponible pour le moment.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .kargoGlassCard(cornerRadius: KargoRayon.secondaire)
        .task(id: c.id) { await chargerIA(c) }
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
