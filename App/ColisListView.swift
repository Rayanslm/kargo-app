import SwiftUI
import UIKit

private enum TriColis: String, CaseIterable, Identifiable {
    case intelligent = "Tri intelligent"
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

    @State private var tri: TriColis = .intelligent
    @State private var recherche = ""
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animKargo: Animation? {
        reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82)
    }

    private var incidentsActifs: [Colis] {
        store.colisActifs.filter { $0.statut == .exception }
    }

    private var retractationsUrgentes: [Colis] {
        store.colis.filter {
            !$0.archive && $0.estDansFenetreRetractation && ($0.joursRestantsRetractation ?? 99) < 3
        }
        .sorted { ($0.dateLimiteRetractation ?? .distantFuture) < ($1.dateLimiteRetractation ?? .distantFuture) }
    }

    private var nbRetractationUrgents: Int {
        retractationsUrgentes.count
    }

    /// Priorité d'affichage pour le tri intelligent (0 = le plus urgent, 5 = livré récent).
    private static func rangPrioriteIntelligente(_ c: Colis) -> Int {
        if c.statut == .exception { return 0 }
        if c.statut == .outForDelivery && !c.aUnCodeRetrait && !c.estEnPointRelais { return 1 }
        if c.estActif && (c.aUnCodeRetrait || c.estEnPointRelais) { return 2 }
        if c.estActif && c.estRetour { return 3 }
        if c.estDansFenetreRetractation && (c.joursRestantsRetractation ?? 99) < 3 { return 3 }
        if c.estActif { return 4 }
        return 5
    }

    private static func trierIntelligemment(_ a: Colis, _ b: Colis) -> Bool {
        let ra = rangPrioriteIntelligente(a)
        let rb = rangPrioriteIntelligente(b)
        if ra != rb { return ra < rb }

        switch ra {
        case 2:
            // Points relais / casiers : retrait le plus urgent en premier, puis présence d'un PIN.
            let la = a.dateLimiteRetrait ?? .distantFuture
            let lb = b.dateLimiteRetrait ?? .distantFuture
            if la != lb { return la < lb }
            if a.aUnCodeRetrait != b.aUnCodeRetrait { return a.aUnCodeRetrait }
            return a.derniereMaj > b.derniereMaj
        case 1, 3, 4:
            // En livraison / transit : date estimée la plus proche, puis progression la plus avancée.
            let da = a.dateLivraisonPourCalendrier ?? .distantFuture
            let db = b.dateLivraisonPourCalendrier ?? .distantFuture
            if da != db { return da < db }
            if abs(a.progression - b.progression) > 0.01 { return a.progression > b.progression }
            return a.derniereMaj > b.derniereMaj
        default:
            // Incidents et livrés récents : les plus récents d'abord.
            return a.derniereMaj > b.derniereMaj
        }
    }

    private var liste: [Colis] {
        var base = store.colisNonArchives

        let q = recherche.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            base = base.filter {
                $0.nom.lowercased().contains(q)
                || $0.marchand.lowercased().contains(q)
                || $0.numeroSuivi.lowercased().contains(q)
                || $0.transporteur.nom.lowercased().contains(q)
                || ($0.noteRelais?.lowercased().contains(q) ?? false)
                || ($0.noteServeur?.lowercased().contains(q) ?? false)
                || ($0.codeRetrait?.lowercased().contains(q) ?? false)
                || $0.lieuExactAffiche.lowercased().contains(q)
            }
        }

        switch tri {
        case .intelligent:
            return base.sorted(by: Self.trierIntelligemment)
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
                    contenuListe(estSplit: true)
                } detail: {
                    if let id = splitSelectionId, store.colis.contains(where: { $0.id == id }) {
                        ColisDetailView(colisId: id)
                    } else {
                        ContentUnavailableView(
                            "Sélectionne un colis",
                            systemImage: "shippingbox.fill",
                            description: Text("Choisis un colis dans la liste pour afficher la carte précise, le code de retrait et l'historique détaillé.")
                        )
                        .background(KargoGlassBackground())
                    }
                }
            } else {
                NavigationStack {
                    contenuListe(estSplit: false)
                        .navigationDestination(item: $navigationId) { id in
                            ColisDetailView(colisId: id)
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

    private func contenuListe(estSplit: Bool) -> some View {
        ZStack {
            KargoGlassBackground()

            List {
                // Bannière alerte auth si serveur protégé et jeton manquant
                if store.authErreur {
                    HStack(spacing: 12) {
                        Image(systemName: "lock.shield.fill")
                            .font(.title3)
                            .foregroundStyle(KargoPalette.ambre)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Serveur Kargo protégé")
                                .font(.subheadline.weight(.semibold))
                            Text("Entre ton jeton Bearer dans Réglages › Sécurité du serveur.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .glassEffect(.regular.tint(KargoPalette.ambre.opacity(0.18)), in: .rect(cornerRadius: KargoRayon.secondaire, style: .continuous))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                }

                // Bannière incidents si présent
                if store.nbIncidents > 0 {
                    Button {
                        KargoHaptics.impact(.light)
                        if let premier = incidentsActifs.first {
                            if estSplit { splitSelectionId = premier.id } else { navigationId = premier.id }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.title3)
                                .foregroundStyle(KargoPalette.carmin)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(store.nbIncidents) colis avec incident")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("Affiché en priorité · touche pour ouvrir")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(KargoPalette.carmin)
                        }
                        .padding(14)
                        .glassEffect(.regular.tint(KargoPalette.carmin.opacity(0.18)).interactive(), in: .rect(cornerRadius: KargoRayon.secondaire, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                }

                // Alerte discrète : délai de rétractation < 3 jours
                if nbRetractationUrgents > 0 {
                    Button {
                        KargoHaptics.selection()
                        if let urgent = retractationsUrgentes.first {
                            if estSplit { splitSelectionId = urgent.id } else { navigationId = urgent.id }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .foregroundStyle(KargoPalette.ambre)
                                .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion && !KargoAnim.estEnTestUI)
                            Text(nbRetractationUrgents == 1 ? "1 retour possible expire sous 3 jours" : "\(nbRetractationUrgents) retours possibles expirent sous 3 jours")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .glassEffect(.regular, in: .capsule)
                    }
                    .buttonStyle(CartePressionStyle())
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }

                // Carte vedette « Prochaine livraison »
                heroCard(estSplit: estSplit)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 8, trailing: 16))

                if liste.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "shippingbox")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(recherche.isEmpty ? "Aucun colis ici" : "Aucun résultat")
                            .font(.headline)
                        Text("Ajoute un numéro de suivi ou synchronise ta boîte Gmail.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                        Button {
                            KargoHaptics.impact(.light)
                            afficherAjout = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus")
                                    .font(.subheadline.weight(.bold))
                                Text("Ajouter un colis")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 36)
                    .frame(maxWidth: .infinity)
                    .kargoGlassCard(cornerRadius: KargoRayon.primaire)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 12, trailing: 16))
                } else if tri == .eta {
                    ForEach(sectionsParEcheance, id: \.groupe.id) { section in
                        Section {
                            ForEach(section.items) { item in
                                ligneColis(item, estSplit: estSplit)
                            }
                        } header: {
                            Text(section.groupe.rawValue)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .textCase(nil)
                                .padding(.leading, 4)
                                .padding(.top, 4)
                        }
                    }
                } else {
                    ForEach(liste) { item in
                        ligneColis(item, estSplit: estSplit)
                    }
                }

                if store.aDesDemos {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(Color.accentColor)
                        Text("Des colis de démo sont affichés.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Retirer") {
                            withAnimation(.snappy) { store.supprimerDemos() }
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .kargoGlassCard(cornerRadius: KargoRayon.secondaire)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 20, trailing: 16))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.bottom, 28, for: .scrollContent)
            .refreshable {
                KargoHaptics.impact(.light)
                await store.rafraichirTout()
            }
        }
        .navigationTitle("Kargo")
        .animation(animKargo, value: liste.map(\.id))
        .animation(animKargo, value: tri)
        .searchable(text: $recherche, prompt: "Nom, n°, boutique, note, code PIN…")
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                if store.gmailConnecte {
                    Button {
                        Task { await lancerApercuGmail() }
                    } label: {
                        if store.enSyncGmail {
                            ProgressView()
                        } else {
                            Image(systemName: "envelope.arrow.triangle.branch")
                        }
                    }
                    .disabled(store.enSyncGmail)
                    .accessibilityLabel("Synchroniser Gmail")
                }

                NavigationLink {
                    StatsView()
                } label: {
                    Image(systemName: "chart.bar.xaxis")
                }
                .accessibilityLabel("Statistiques")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker("Trier par", selection: $tri) {
                        ForEach(TriColis.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .accessibilityLabel("Trier")

                Button {
                    KargoHaptics.impact(.light)
                    afficherAjout = true
                } label: {
                    Image(systemName: "plus")
                        .fontWeight(.semibold)
                }
                .accessibilityLabel("Ajouter un colis")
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
            carteColis(item, estSelectionne: estSplit && splitSelectionId == item.id)
        }
        .buttonStyle(CartePressionStyle())
        .modifier(ApparitionCascade(index: liste.firstIndex(where: { $0.id == item.id }) ?? 0))
        .transition(.opacity)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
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

    /// Prochain colis actif : date estimée la plus proche, sinon le plus avancé.
    private var prochainColis: Colis? {
        store.colisActifs.min { a, b in
            let d1 = a.dateLivraisonPourCalendrier ?? .distantFuture
            let d2 = b.dateLivraisonPourCalendrier ?? .distantFuture
            if d1 == d2 { return a.progression > b.progression }
            return d1 < d2
        }
    }

    private var couleurPastille: Color {
        if !store.serveurPersonnelActive { return KargoPalette.emeraude }
        if store.authErreur { return KargoPalette.ambre }
        return store.serveurEnLigne == true ? KargoPalette.emeraude : (store.serveurEnLigne == false ? KargoPalette.ambre : Color.secondary)
    }

    private var contenuPastille: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(couleurPastille)
                .frame(width: 7, height: 7)
            Text("\(store.colisActifs.count) en cours")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .contentTransition(.numericText(value: Double(store.colisActifs.count)))
                .animation(animKargo, value: store.colisActifs.count)
        }
    }

    private var pastilleServeur: some View {
        Button {
            KargoHaptics.selection()
            afficherEtatServeur = true
        } label: {
            contenuPastille
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .popover(isPresented: $afficherEtatServeur, arrowEdge: .top) {
            panneauEtatServeur
                .presentationCompactAdaptation(.popover)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(store.colisActifs.count) colis en cours, \(libelleEtatServeur.lowercased())")
        .accessibilityHint("Affiche l'état du suivi Kargo")
    }

    private var libelleEtatServeur: String {
        if !store.serveurPersonnelActive { return "Autonome · Local" }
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle().fill(couleurPastille).frame(width: 9, height: 9)
                Text(libelleEtatServeur).font(.headline)
                Spacer(minLength: 8)
                if !store.serveurPersonnelActive {
                    Text("Kargo 2.0")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .glassEffect(.regular.tint(KargoPalette.emeraude.opacity(0.18)), in: .capsule)
                } else if let route = store.routeServeurActive {
                    Text(route)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .glassEffect(.regular.tint(Color.accentColor.opacity(0.18)), in: .capsule)
                }
            }
            if !store.serveurPersonnelActive {
                let cov = store.couvertureLocale
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("Catalogue local") {
                        Text("\(cov.total) transporteurs")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                    LabeledContent("Suivi direct intégré") {
                        Text("\(cov.directsPublics) connecteurs")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(KargoPalette.emeraude)
                    }
                    LabeledContent("Clé La Poste / 17TRACK") {
                        Text("\(store.aCleLaPoste ? "LP" : "—") / \(store.aCle17Track ? "17T" : "—")")
                            .font(.caption.monospaced())
                            .foregroundStyle((store.aCleLaPoste || store.aCle17Track) ? KargoPalette.emeraude : .secondary)
                    }
                    LabeledContent("Gmail direct") {
                        Text(store.gmailConnecteLocal ? "Connecté" : "Non lié")
                            .font(.subheadline)
                            .foregroundStyle(store.gmailConnecteLocal ? KargoPalette.emeraude : .secondary)
                    }
                    LabeledContent("Prédiction IA") {
                        Text(store.aCleGemini ? "Locale + Gemini" : "Moteur local")
                            .font(.subheadline)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .font(.subheadline)
                Button {
                    KargoHaptics.selection()
                    testServeurEnCours = true
                    Task {
                        await store.rafraichirTout()
                        testServeurEnCours = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        if testServeurEnCours {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text("Actualiser les colis").font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glass)
                .disabled(testServeurEnCours)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("Adresse") {
                        Text(urlActiveCourte)
                            .font(.caption.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    LabeledContent("Latence") {
                        if let ms = store.latenceServeurMs {
                            Text("\(ms) ms")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(couleurLatence(ms))
                                .contentTransition(.numericText(value: Double(ms)))
                        } else {
                            Text("—").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Dernière vérif.") {
                        Text(store.derniereVerificationServeur.map { $0.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).hour().minute().second()) } ?? "—")
                            .font(.subheadline.monospacedDigit())
                    }
                    LabeledContent("kargo-server") {
                        Text(store.versionServeur.map { "v\($0)" } ?? "—")
                            .font(.subheadline.monospacedDigit())
                    }
                    LabeledContent("Transporteurs") {
                        Text(store.nbTransporteursServeur.map { "\($0)" } ?? "—")
                            .font(.subheadline.monospacedDigit())
                    }
                }
                .font(.subheadline)
                Button {
                    KargoHaptics.selection()
                    testServeurEnCours = true
                    Task {
                        await store.verifierServeur()
                        testServeurEnCours = false
                        if store.serveurEnLigne == true { KargoHaptics.success() }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if testServeurEnCours {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "bolt.horizontal.circle")
                        }
                        Text("Tester maintenant").font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glass)
                .disabled(testServeurEnCours)
            }
        }
        .padding(16)
        .frame(width: 300)
        .animation(animKargo, value: store.latenceServeurMs)
    }

    @ViewBuilder
    private func heroCard(estSplit: Bool) -> some View {
        if let c = prochainColis {
            Button {
                KargoHaptics.selection()
                if estSplit { splitSelectionId = c.id } else { navigationId = c.id }
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("PROCHAINE LIVRAISON")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        Spacer()
                        contenuPastille
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .hidden()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.nom)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text(c.compteAReboursETA ?? c.statut.libelle)
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(c.statut.couleur)
                                .contentTransition(.numericText())
                            Text("· \(c.transporteur.nom)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    BarreEtapes(statut: c.statut, progression: c.progression)
                        .animation(animKargo, value: c.progression)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect(cornerRadius: KargoRayon.primaire, style: .continuous))
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: KargoRayon.primaire, style: .continuous))
            }
            .buttonStyle(CartePressionStyle())
            .accessibilityHint("Ouvre la fiche du colis")
            .overlay(alignment: .topTrailing) {
                pastilleServeur
                    .padding(.top, 14)
                    .padding(.trailing, 14)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("PROCHAINE LIVRAISON")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    pastilleServeur
                }
                Text("Rien en route pour l'instant")
                    .font(.title3.weight(.semibold))
                Text("Ajoute un numéro de suivi ou synchronise Gmail : ton prochain colis s'affichera ici.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: KargoRayon.primaire, style: .continuous))
        }
    }

    private func carteColis(_ c: Colis, estSelectionne: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: KargoRayon.tuile, style: .continuous)
                        .fill(c.statut.couleur.opacity(0.16))
                        .frame(width: 40, height: 40)
                    Image(systemName: c.transporteur.symbole)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(c.statut.couleur)
                        .symbolEffect(.pulse, options: .repeating, isActive: c.statut == .outForDelivery && !reduceMotion && !KargoAnim.estEnTestUI)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(c.nom)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if liveManager.estEpingle(c) {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(Color.accentColor)
                        }
                        if c.estRetour {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.uturn.left")
                                Text("Retour")
                            }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(KargoPalette.indigo)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(KargoPalette.indigo.opacity(0.14), in: .capsule)
                        } else if c.estDansFenetreRetractation, let jours = c.joursRestantsRetractation, jours < 3 {
                            let couleurRetract: Color = jours <= 1 ? KargoPalette.carmin : (jours < 3 ? KargoPalette.ambre : KargoPalette.indigo)
                            let labelJours = jours == 0 ? "Dernier j." : "Rétract. \(jours)j"
                            HStack(spacing: 3) {
                                Image(systemName: jours < 3 ? "exclamationmark.circle.fill" : "clock")
                                Text(labelJours)
                            }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(couleurRetract)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(couleurRetract.opacity(0.14), in: .capsule)
                        }
                    }
                    Text(c.lieuExactAffiche.isEmpty ? c.marchand : c.lieuExactAffiche)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                StatutBadge(statut: c.statut)
            }

            ProgressView(value: min(max(c.progression, 0.05), 1.0))
                .tint(c.statut.couleur)
                .animation(animKargo, value: c.progression)

            HStack(spacing: 12) {
                Text(c.transporteur.nom)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 12)
                HStack(spacing: 8) {
                    if c.statut == .outForDelivery, let drv = c.suiviLivreur, drv.aInfosUtiles {
                        HStack(spacing: 3) {
                            Image(systemName: drv.coordonnee != nil ? "location.fill" : "box.truck.fill")
                            Text(drv.arretsRestants.map { "\($0) arrêt\($0 > 1 ? "s" : "")" } ?? (drv.creneau ?? "En direct"))
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(KargoPalette.emeraude)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(KargoPalette.emeraude.opacity(0.14), in: .capsule)
                        .lineLimit(1)
                    } else if c.statut == .outForDelivery, c.urlSuiviLivreurOfficiel != nil {
                        HStack(spacing: 3) {
                            Image(systemName: "location.fill")
                            Text("Live")
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(KargoPalette.emeraude)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(KargoPalette.emeraude.opacity(0.14), in: .capsule)
                    }
                    if let pin = c.codeRetrait, !pin.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.open.fill")
                            Text(pin)
                        }
                        .font(.caption2.monospaced().weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: .capsule)
                    }
                    if let eta = c.compteAReboursETA {
                        Text(eta)
                            .contentTransition(.numericText())
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(c.statut.couleur)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(14)
        .kargoGlassCard(cornerRadius: KargoRayon.secondaire, interactive: true)
        .overlay(
            RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous)
                .stroke(estSelectionne ? Color.accentColor : Color.clear, lineWidth: 2)
        )
    }
}


/// Retour tactile léger au toucher des cartes (respecte Réduire les animations).
struct CartePressionStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.982 : 1)
            .opacity(configuration.isPressed ? 0.94 : 1)
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.22), value: configuration.isPressed)
    }
}
