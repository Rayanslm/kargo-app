import SwiftUI
import UIKit

private enum FiltreColis: String, CaseIterable, Identifiable {
    case enCours = "En cours"
    case livraison = "Livraison"
    case relais = "Relais"
    case retours = "Retours"
    case incidents = "Incidents"
    case livres = "Livrés"
    var id: String { rawValue }
}

private enum TriColis: String, CaseIterable, Identifiable {
    case eta = "Livraison la plus proche"
    case derniereMaj = "Dernière mise à jour"
    case transporteur = "Transporteur"
    case ajoutRecent = "Ajout récent"
    var id: String { rawValue }
}

private enum GroupeEcheance: String, CaseIterable, Identifiable {
    case aujourdhui = "Aujourd'hui"
    case demain = "Demain"
    case cetteSemaine = "Cette semaine"
    case plusTard = "Plus tard"
    case enAttente = "En attente"
    var id: String { rawValue }

    static func pour(_ colis: Colis) -> GroupeEcheance {
        guard let target = colis.dateLivraisonPourCalendrier else { return .enAttente }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: target)).day ?? 0
        if days <= 0 { return .aujourdhui }
        if days == 1 { return .demain }
        if days <= 7 { return .cetteSemaine }
        return .plusTard
    }
}

struct ColisListView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.ouvrirReglages) private var ouvrirReglages
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var filtre: FiltreColis = .enCours
    @State private var tri: TriColis = .eta
    @State private var afficherAjout = false
    @State private var colisGuichet: Colis?
    @State private var navigationId: UUID?
    @State private var splitSelectionId: UUID?
    @State private var liveManager = LiveActivityManager.shared
    @State private var afficherEtatServeur = false
    @State private var testServeurEnCours = false
    @State private var gmailCandidats: [GmailParcelDTO] = []
    @State private var gmailScanned = 0
    @State private var afficherApercuGmail = false

    private var nbRetractationUrgents: Int {
        store.colis.filter {
            !$0.archive && $0.estDansFenetreRetractation && ($0.joursRestantsRetractation ?? 99) < 3
        }.count
    }

    private var liste: [Colis] {
        let base: [Colis]
        switch filtre {
        case .enCours:
            base = store.colisActifs
        case .livraison:
            base = store.colisActifs.filter { $0.statut == .outForDelivery && !$0.aUnCodeRetrait && !$0.estEnPointRelais }
        case .relais:
            base = store.colisActifs.filter { $0.aUnCodeRetrait || $0.estEnPointRelais }
        case .retours:
            base = store.colis.filter { !$0.archive && ($0.estRetour || $0.estDansFenetreRetractation) }
        case .incidents:
            base = store.colisActifs.filter { $0.statut == .exception }
        case .livres:
            base = store.colisLivres
        }

        switch tri {
        case .derniereMaj:
            return base.sorted { $0.derniereMaj > $1.derniereMaj }
        case .ajoutRecent:
            return base.sorted { $0.dateAjout > $1.dateAjout }
        case .transporteur:
            return base.sorted { $0.transporteur.nom.localizedCaseInsensitiveCompare($1.transporteur.nom) == .orderedAscending }
        case .eta:
            return base.sorted {
                let d1 = $0.dateLivraisonPourCalendrier ?? .distantFuture
                let d2 = $1.dateLivraisonPourCalendrier ?? .distantFuture
                if d1 == d2 { return $0.derniereMaj > $1.derniereMaj }
                return d1 < d2
            }
        }
    }

    private var sectionsParEcheance: [(groupe: GroupeEcheance, items: [Colis])] {
        var dict: [GroupeEcheance: [Colis]] = [:]
        for item in liste {
            let g = GroupeEcheance.pour(item)
            dict[g, default: []].append(item)
        }
        return GroupeEcheance.allCases.compactMap { g in
            guard let items = dict[g], !items.isEmpty else { return nil }
            return (groupe: g, items: items)
        }
    }

    var body: some View {
        Group {
            if sizeClass == .regular {
                NavigationSplitView {
                    contenuPrincipal(estSplit: true)
                } detail: {
                    if let id = splitSelectionId, store.colis.contains(where: { $0.id == id }) {
                        ColisDetailView(colisId: id)
                    } else {
                        ContentUnavailableView(
                            "Sélectionne un colis",
                            systemImage: "shippingbox.fill",
                            description: Text("Choisis un colis dans la liste pour voir son suivi.")
                        )
                    }
                }
            } else {
                NavigationStack {
                    contenuPrincipal(estSplit: false)
                        .navigationDestination(item: $navigationId) { id in
                            ColisDetailView(colisId: id, defilerEnBasCapture: estCaptureDetailBas)
                        }
                }
            }
        }
        .sheet(isPresented: $afficherAjout) {
            AjouterColisView()
        }
        .sheet(isPresented: $afficherApercuGmail) {
            GmailImportPreviewSheet(candidats: gmailCandidats, scannedCount: gmailScanned)
        }
        .sheet(isPresented: $afficherEtatServeur) {
            NavigationStack {
                panneauEtatServeur
                    .navigationTitle("État du serveur")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fermer") { afficherEtatServeur = false }
                        }
                    }
            }
            .presentationDetents([.medium])
        }
        .sheet(item: $colisGuichet) { c in
            GuichetPassView(colis: c)
        }
        .onChange(of: store.colisSelectionnePourDetail, initial: true) { _, newValue in
            guard let id = newValue else { return }
            if sizeClass == .regular {
                splitSelectionId = id
                store.colisSelectionnePourDetail = nil
            } else {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    if store.colis.contains(where: { $0.id == id }) {
                        navigationId = id
                    }
                    if store.colisSelectionnePourDetail == id {
                        store.colisSelectionnePourDetail = nil
                    }
                }
            }
        }
    }

    private var estCaptureDetailBas: Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--screenshot-tab"), i + 1 < args.count else { return false }
        return args[i + 1] == "detail-bas"
    }

    private var estCaptureAccueilBas: Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--screenshot-tab"), i + 1 < args.count else { return false }
        return args[i + 1] == "accueil-bas"
    }

    private var aBannieres: Bool {
        store.authErreur || store.serveurEnLigne == false || store.nbIncidents > 0 || nbRetractationUrgents > 0
    }

    private var filtreActif: Bool {
        filtre != .enCours || tri != .eta
    }

    private func contenuPrincipal(estSplit: Bool) -> some View {
        Group {
            if liste.isEmpty && !aBannieres {
                // ContentUnavailableView hors List : le bouton prominent garde son icône « + » blanche nette.
                ContentUnavailableView {
                    Label("Aucun colis en cours", systemImage: "shippingbox")
                } description: {
                    Text(filtre == .enCours
                         ? "Ajoute un numéro de suivi ou synchronise Gmail."
                         : "Aucun colis ne correspond au filtre « \(filtre.rawValue) ».")
                } actions: {
                    if filtre != .enCours {
                        Button("Afficher tous les colis") {
                            filtre = .enCours
                        }
                        .buttonStyle(.bordered)
                    }
                    Button {
                        KargoHaptics.impact(.light)
                        afficherAjout = true
                    } label: {
                        Label("Ajouter un colis", systemImage: "plus")
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("bouton-ajouter-vide")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemGroupedBackground))
            } else {
                ScrollViewReader { proxy in
                List {
                    if store.serveurEnLigne == false && !store.authErreur {
                        Section {
                            HStack(spacing: 12) {
                                Image(systemName: "wifi.exclamationmark")
                                    .foregroundStyle(KargoPalette.ambre)
                                Text("Serveur injoignable")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Button("Réessayer") {
                                    KargoHaptics.selection()
                                    Task {
                                        await store.verifierServeur(synchroAuto: true)
                                        await store.rafraichirTout()
                                    }
                                }
                                .font(.subheadline.weight(.semibold))
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    if store.authErreur {
                        Section {
                            Button {
                                ouvrirReglages()
                            } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Serveur Kargo protégé")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text("Entre ton jeton Bearer dans Réglages › Avancé.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                } icon: {
                                    Image(systemName: "lock.shield.fill")
                                        .foregroundStyle(KargoPalette.ambre)
                                }
                            }
                        }
                    }

                    if store.nbIncidents > 0 || nbRetractationUrgents > 0 {
                        Section {
                            if store.nbIncidents > 0 {
                                Button {
                                    KargoHaptics.impact(.light)
                                    filtre = filtre == .incidents ? .enCours : .incidents
                                } label: {
                                    Label {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(store.nbIncidents == 1 ? "1 colis avec incident" : "\(store.nbIncidents) colis avec incident")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            Text(filtre == .incidents ? "Filtre actif — touche pour tout afficher" : "Touche pour afficher")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    } icon: {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .foregroundStyle(KargoPalette.carmin)
                                    }
                                }
                            }

                            if nbRetractationUrgents > 0 {
                                Button {
                                    KargoHaptics.selection()
                                    filtre = .retours
                                } label: {
                                    Label {
                                        Text(nbRetractationUrgents == 1 ? "1 retour possible expire sous 3 jours" : "\(nbRetractationUrgents) retours possibles expirent sous 3 jours")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                    } icon: {
                                        Image(systemName: "arrow.uturn.backward.circle.fill")
                                            .foregroundStyle(KargoPalette.ambre)
                                    }
                                }
                            }
                        }
                    }

                    if liste.isEmpty {
                        Section {
                            VStack(spacing: 8) {
                                Text("Aucun colis ne correspond à ce filtre.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Button("Tout afficher") { filtre = .enCours }
                                    .font(.subheadline.weight(.medium))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                        }
                    } else if tri == .eta {
                        ForEach(sectionsParEcheance, id: \.groupe.id) { section in
                            Section(section.groupe.rawValue) {
                                ForEach(section.items) { item in
                                    ligneColis(item, estSplit: estSplit)
                                }
                            }
                        }
                    } else {
                        Section(filtre.rawValue) {
                            ForEach(liste) { item in
                                ligneColis(item, estSplit: estSplit)
                            }
                        }
                    }

                    if store.aDesDemos {
                        Section {
                            HStack {
                                Label("Des colis de démo sont affichés.", systemImage: "sparkles")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Retirer") {
                                    withAnimation(.snappy) { store.supprimerDemos() }
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }
                        .id("accueil-bas")
                    }
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(16)
                .refreshable {
                    KargoHaptics.impact(.light)
                    await store.rafraichirTout()
                }
                .task(id: estCaptureAccueilBas) {
                    guard estCaptureAccueilBas else { return }
                    try? await Task.sleep(for: .milliseconds(900))
                    withAnimation(.easeOut(duration: 0.25)) {
                        if store.aDesDemos {
                            proxy.scrollTo("accueil-bas", anchor: .bottom)
                        } else if let dernier = liste.last {
                            proxy.scrollTo(dernier.id, anchor: .bottom)
                        }
                    }
                }
                }
            }
        }
        .navigationTitle("Colis")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    KargoHaptics.selection()
                    ouvrirReglages()
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Réglages")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker("Filtrer", selection: $filtre) {
                        ForEach(FiltreColis.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    Divider()
                    Picker("Trier par", selection: $tri) {
                        ForEach(TriColis.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    Divider()
                    if store.gmailStatus.connected {
                        Button {
                            Task { await lancerApercuGmail() }
                        } label: {
                            Label(store.enSyncGmail ? "Synchronisation…" : "Synchroniser Gmail", systemImage: "envelope.arrow.triangle.branch")
                        }
                        .disabled(store.enSyncGmail)
                    }
                    Button {
                        afficherEtatServeur = true
                    } label: {
                        Label("État du serveur (\(libelleEtatServeur))", systemImage: "server.rack")
                    }
                } label: {
                    Image(systemName: filtreActif ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("Filtrer et trier")

                Button {
                    KargoHaptics.impact(.light)
                    afficherAjout = true
                } label: {
                    Image(systemName: "plus")
                        .fontWeight(.semibold)
                }
                .accessibilityLabel("Ajouter un colis")
                .accessibilityIdentifier("bouton-ajouter-barre")
            }
        }
    }

    private func ligneColis(_ item: Colis, estSplit: Bool) -> some View {
        Button {
            KargoHaptics.selection()
            if estSplit {
                splitSelectionId = item.id
            } else {
                navigationId = item.id
            }
        } label: {
            rowContent(item, estSelectionne: estSplit && splitSelectionId == item.id)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if item.estActif {
                Button {
                    Task {
                        let msg = await liveManager.basculer(item)
                        store.afficherBandeau(msg)
                    }
                } label: {
                    let epingle = liveManager.estEpingle(item)
                    Label(epingle ? "Retirer" : "Épingler", systemImage: epingle ? "pin.slash" : "pin")
                }
                .tint(Color.accentColor)
            }
            Button {
                UIPasteboard.general.string = item.numeroSuivi
                KargoHaptics.success()
                store.afficherBandeau("Numéro copié !")
            } label: {
                Label("Copier", systemImage: "doc.on.doc")
            }
            .tint(.secondary)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                store.supprimer(item.id)
            } label: {
                Label("Supprimer", systemImage: "trash")
            }
            Button {
                store.archiver(item.id, archive: true)
            } label: {
                Label("Archiver", systemImage: "archivebox")
            }
            .tint(.indigo)
        }
        .contextMenu {
            if item.estActif || item.aUnCodeRetrait || item.estEnPointRelais {
                Button {
                    KargoHaptics.impact(.light)
                    colisGuichet = item
                } label: {
                    Label("Présenter au guichet", systemImage: "qrcode")
                }
            }
            if item.estActif {
                Button {
                    Task {
                        let msg = await liveManager.basculer(item)
                        store.afficherBandeau(msg)
                    }
                } label: {
                    let epingle = liveManager.estEpingle(item)
                    Label(epingle ? "Retirer la Live Activity" : "Épingler (Live Activity)", systemImage: epingle ? "pin.slash" : "pin")
                }
            }
            if let pin = item.codeRetrait, !pin.isEmpty {
                Button {
                    UIPasteboard.general.string = pin
                    KargoHaptics.success()
                    store.afficherBandeau("Code de retrait copié !")
                } label: {
                    Label("Copier le code PIN (\(pin))", systemImage: "lock.open.fill")
                }
            }
            Button {
                UIPasteboard.general.string = item.numeroSuivi
                KargoHaptics.success()
                store.afficherBandeau("Numéro copié !")
            } label: {
                Label("Copier le n°", systemImage: "doc.on.doc")
            }
            Button {
                store.archiver(item.id, archive: true)
            } label: {
                Label("Archiver", systemImage: "archivebox")
            }
            Button(role: .destructive) {
                store.supprimer(item.id)
            } label: {
                Label("Supprimer", systemImage: "trash")
            }
        }
        .listRowBackground(estSplit && splitSelectionId == item.id ? Color.accentColor.opacity(0.12) : nil)
    }

    @ViewBuilder
    private func rowContent(_ c: Colis, estSelectionne: Bool) -> some View {
        let lieu = c.lieuExactAffiche.isEmpty ? c.marchand : c.lieuExactAffiche
        let sousTitre = lieu.isEmpty ? c.transporteur.nom : "\(c.transporteur.nom) · \(lieu)"
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(c.statut.couleur.opacity(0.14))
                            .frame(width: 36, height: 36)
                        Image(systemName: c.transporteur.symbole)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(c.statut.couleur)
                    }
                    .accessibilityHidden(true)
                    if liveManager.estEpingle(c) {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.accentColor)
                            .accessibilityLabel("Épinglé")
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }

                Text(c.nom)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)

                if let alerte = c.alerteBlocage {
                    LigneBlocageCarte(alerte: alerte)
                } else {
                    Text(sousTitre)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }

                StatutBadge(statut: c.statut)

                if let eta = c.compteAReboursETA, c.alerteBlocage == nil {
                    Text(eta)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 8)
            .contentShape(.rect)
        } else {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(c.statut.couleur.opacity(0.14))
                        .frame(width: 36, height: 36)
                    Image(systemName: c.transporteur.symbole)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(c.statut.couleur)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(c.nom)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if liveManager.estEpingle(c) {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(Color.accentColor)
                                .accessibilityLabel("Épinglé")
                        }
                        Spacer(minLength: 4)
                    }

                    if let alerte = c.alerteBlocage {
                        LigneBlocageCarte(alerte: alerte)
                    } else {
                        Text(sousTitre)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 8) {
                        StatutBadge(statut: c.statut)
                        Spacer(minLength: 4)
                        if let eta = c.compteAReboursETA, c.alerteBlocage == nil {
                            Text(eta)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
    }

    private func lancerApercuGmail() async {
        do {
            let scan = try await store.analyserGmail(days: 45)
            gmailCandidats = scan.parcels
            gmailScanned = scan.scanned
            afficherApercuGmail = true
        } catch {
            KargoHaptics.error()
            store.afficherBandeau(error.localizedDescription)
        }
    }

    private var couleurPastille: Color {
        if store.authErreur { return KargoPalette.ambre }
        return store.serveurEnLigne == true ? KargoPalette.emeraude : (store.serveurEnLigne == false ? KargoPalette.ambre : Color.secondary)
    }

    private var libelleEtatServeur: String {
        if store.authErreur { return "Auth requise" }
        switch store.serveurEnLigne {
        case true: return "Connecté"
        case false: return "Hors ligne"
        default: return "Vérification…"
        }
    }

    private func couleurLatence(_ ms: Int) -> Color {
        ms < 80 ? KargoPalette.emeraude : (ms < 250 ? KargoPalette.ambre : KargoPalette.carmin)
    }

    private var urlActiveCourte: String {
        guard let u = store.urlServeurActive else { return "—" }
        return u.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
    }

    private var panneauEtatServeur: some View {
        List {
            Section {
                LabeledContent("Statut") {
                    HStack(spacing: 6) {
                        Circle().fill(couleurPastille).frame(width: 8, height: 8)
                        Text(libelleEtatServeur).fontWeight(.medium)
                    }
                }
                if let route = store.routeServeurActive {
                    LabeledContent("Route", value: route)
                }
                LabeledContent("Adresse") {
                    Text(urlActiveCourte)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                LabeledContent("Latence") {
                    if let ms = store.latenceServeurMs {
                        Text("\(ms) ms")
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundStyle(couleurLatence(ms))
                    } else {
                        Text("—").foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Dernière vérif.") {
                    Text(store.derniereVerificationServeur.map { $0.formatted(KargoFormat.dateHeureMinuteSecondeFR) } ?? "—")
                        .monospacedDigit()
                }
                LabeledContent("kargo-server", value: store.versionServeur.map { "v\($0)" } ?? "—")
                LabeledContent("Transporteurs", value: store.nbTransporteursServeur.map { "\($0)" } ?? "—")
            }

            Section {
                Button {
                    KargoHaptics.selection()
                    testServeurEnCours = true
                    Task {
                        await store.verifierServeur(synchroAuto: false)
                        testServeurEnCours = false
                    }
                } label: {
                    HStack {
                        if testServeurEnCours {
                            ProgressView().padding(.trailing, 4)
                        }
                        Text("Tester maintenant")
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(testServeurEnCours)
            }
        }
        .listStyle(.insetGrouped)
    }
}
