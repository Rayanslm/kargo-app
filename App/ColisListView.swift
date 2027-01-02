import SwiftUI
import MapKit
import UIKit

private enum KargoHomeSurface {
    static let claireNeutre = Color(red: 0.89, green: 0.90, blue: 0.92)
}
private enum KargoHeroRaccordBas {
    static let recouvrement: CGFloat = 42
    static let debord: CGFloat = 10
    static let hauteur: CGFloat = recouvrement + debord
}
enum KargoHomeHeroMetrics {
    static let standardHeight: CGFloat = 540
    static let compactHeight: CGFloat = 344
    static let accessibilityHeight: CGFloat = 640

    static func height(isCompactVertical: Bool, isAccessibilitySize: Bool) -> CGFloat {
        if isAccessibilitySize { return accessibilityHeight }
        if isCompactVertical { return compactHeight }
        return standardHeight
    }
}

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
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(KargoReglagesPartages.masquerPinVerrouilleKey) private var masquerPinVerrouille = true
    @AppStorage(KargoReglagesPartages.heroApercuColisActifsKey) private var heroApercuColisActifs = true

    @State private var tri: TriColis = .intelligent
    @State private var recherche = ""
    @State private var afficherRecherche = false
    @FocusState private var champRechercheActif: Bool
    @State private var afficherAjout = false
    @State private var numeroPreRempliAjout = ""
    @State private var lienPressePapiersDetecte = false
    @State private var dernierChangeCountPressePapiers = -1
    @State private var colisGuichet: Colis?
    @State private var navigationId: UUID?
    @State private var splitSelectionId: UUID?
    @State private var heroSelectedId: UUID?
    @State private var progressionDefilementHero: CGFloat = 0
    @State private var distanceTirageHero: CGFloat = 0
    @State private var actualisationEnCours = false
    @State private var heroSelectionInitialisee = false
    @State private var liveManager = LiveActivityManager.shared
    @State private var afficherEtatServeur = false
    @State private var testServeurEnCours = false
    @State private var gmailCandidats: [GmailParcelDTO] = []
    @State private var gmailScanned = 0
    @State private var afficherApercuGmail = false
    @State private var gmailErreur: String?
    @State private var afficherAlerteGmail = false

    private var animKargo: Animation? {
        reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.84)
    }

    private var rechercheActive: Bool {
        afficherRecherche || !recherche.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hauteurHero: CGFloat {
        KargoHomeHeroMetrics.height(
            isCompactVertical: verticalSizeClass == .compact,
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
        )
    }

    @MainActor
    private var margeScrollBasTabBar: CGFloat {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
        guard let window = scene?.windows.first(where: \.isKeyWindow) else { return KargoLayout.margeBasTabBar }
        let safeAreaBas = window.safeAreaInsets.bottom
        guard let tabBar = trouverTabBar(dans: window) else {
            return max(KargoLayout.margeBasTabBar, 49 + safeAreaBas + 16)
        }
        let frameTabBar = tabBar.convert(tabBar.bounds, to: window)
        // La frame UIKit peut rester au bas de la fenêtre avec la barre Liquid Glass flottante;
        // garder une réserve minimale et ajouter 16 pt au-dessus de son bord visuel mesuré.
        let margeSelonCadre = max(0, window.bounds.maxY - frameTabBar.minY) + 16
        return max(KargoLayout.margeBasTabBar, margeSelonCadre)
    }

    @MainActor
    private func trouverTabBar(dans vue: UIView) -> UITabBar? {
        if let tabBar = vue as? UITabBar, !tabBar.isHidden, tabBar.alpha > 0.01 {
            return tabBar
        }
        for enfant in vue.subviews.reversed() {
            if let tabBar = trouverTabBar(dans: enfant) { return tabBar }
        }
        return nil
    }

    private var incidentsActifs: [Colis] {
        store.colisActifs.filter { $0.statutEffectif == .exception }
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
        if c.statutEffectif == .exception { return 0 }
        if c.statutEffectif == .outForDelivery && !c.aUnCodeRetrait && !c.estEnPointRelais { return 1 }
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
            let la = a.dateLimiteRetrait ?? .distantFuture
            let lb = b.dateLimiteRetrait ?? .distantFuture
            if la != lb { return la < lb }
            if a.aUnCodeRetrait != b.aUnCodeRetrait { return a.aUnCodeRetrait }
            return a.derniereMaj > b.derniereMaj
        case 1, 3, 4:
            let da = a.dateLivraisonPourCalendrier ?? .distantFuture
            let db = b.dateLivraisonPourCalendrier ?? .distantFuture
            if da != db { return da < db }
            if abs(a.progression - b.progression) > 0.01 { return a.progression > b.progression }
            return a.derniereMaj > b.derniereMaj
        default:
            return a.derniereMaj > b.derniereMaj
        }
    }

    private var colisHero: [Colis] {
        store.colisActifs.sorted(by: Self.trierIntelligemment)
    }

    private var heroIndexCourant: Int {
        guard let id = heroSelectedId,
              let idx = colisHero.firstIndex(where: { $0.id == id }) else {
            return 0
        }
        return idx
    }

    private func naviguerHero(delta: Int) {
        let total = colisHero.count
        guard total > 1 else { return }
        let next = (heroIndexCourant + delta + total) % total
        withAnimation(KargoAnim.interaction(reduceMotion)) {
            heroSelectedId = colisHero[next].id
        }
    }

    @ViewBuilder
    private func heroSwipeTransition<Content: View>(_ content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.scrollTransition(.interactive, axis: .horizontal) { transitionContent, phase in
                transitionContent
                    .opacity(Double(1 - min(abs(phase.value), 1) * 0.10))
                    .scaleEffect(1 - min(abs(phase.value), 1) * 0.025)
            }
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
                            description: Text("Choisis un colis dans la liste pour afficher la carte précise, les preuves photo, le code de retrait et l'historique.")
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
        .sheet(isPresented: $afficherAjout, onDismiss: {
            champRechercheActif = false
            numeroPreRempliAjout = ""
        }) {
            AjouterColisView(numeroInitial: numeroPreRempliAjout)
        }
        .task {
            await detecterPressePapiersSilencieusement()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await detecterPressePapiersSilencieusement() }
            }
        }
        .sheet(isPresented: $afficherApercuGmail) {
            GmailImportPreviewSheet(candidats: gmailCandidats, scannedCount: gmailScanned)
        }
        .sheet(item: $colisGuichet) { c in
            GuichetPassView(colis: c)
        }
        .alert("Synchronisation Gmail impossible", isPresented: $afficherAlerteGmail) {
            Button("Réessayer") { Task { await lancerApercuGmail() } }
            Button("Fermer", role: .cancel) {}
        } message: {
            Text(gmailErreur ?? "La connexion Gmail n’a pas abouti.")
        }
        .onChange(of: colisHero.map(\.id), initial: true) { _, ids in
            if ids.isEmpty {
                heroSelectedId = nil
            } else if let current = heroSelectedId, ids.contains(current) {
                return
            } else {
                heroSelectedId = ids.first
            }
        }
        .onChange(of: heroSelectedId) { oldId, newId in
            guard newId != nil else { return }
            if heroSelectionInitialisee && oldId != nil && oldId != newId {
                KargoHaptics.selection()
            }
            if !heroSelectionInitialisee {
                heroSelectionInitialisee = true
            }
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

    /// Crée une vraie Live Activity uniquement pour la capture CI de la Dynamic Island.
    /// Ce chemin est inaccessible en usage normal et n'active jamais l'auto-épinglage.
    @MainActor
    private func preparerLiveActivityCapture() async {
        guard ProcessInfo.processInfo.arguments.contains("--screenshot-live-activity") else { return }
        // Le chargement initial du store peut finir après l'apparition de la vue.
        var colisActif: Colis?
        for _ in 0..<12 {
            if let colis = store.colisActifs.first {
                colisActif = colis
                break
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        guard let colis = colisActif else {
            store.afficherBandeau("Capture Dynamic Island impossible : aucun colis actif après chargement.")
            return
        }
        let resultat = await LiveActivityManager.shared.epingler(colis, automatique: false, preparerCarte: false)
        store.afficherBandeau(resultat, duree: 60)
    }

    private func ouvrirColis(_ id: UUID, estSplit: Bool) {
        KargoHaptics.selection()
        if estSplit {
            splitSelectionId = id
        } else {
            navigationId = id
        }
    }

    @MainActor
    private func rafraichirDepuisAccueil() async {
        withAnimation(KargoAnim.interaction(reduceMotion)) {
            actualisationEnCours = true
        }
        defer {
            withAnimation(KargoAnim.interaction(reduceMotion)) {
                actualisationEnCours = false
            }
        }
        await store.rafraichirTout()
        await store.synchroniserGmailSilencieusementSiConnecte(forcer: true)
    }

    // MARK: - Contenu principal plein écran façon Apple TV

    private func contenuListe(estSplit: Bool) -> some View {
        ZStack(alignment: .top) {
            KargoGlassBackground()

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // Réserver la hauteur de la barre flottante + zone de statut.
                    // Sans cet inset, le premier colis passe derrière l'en-tête.
                    if rechercheActive {
                        barreRechercheOuverte
                            .padding(.top, 10)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 10)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        // Le pull rend le contentOffset négatif; l’inverse annule le rebond vertical du ScrollView.
                        if !rechercheActive && !store.colisActifs.isEmpty {
                            // Le panneau d’informations et l’estimation sont intégrés à chaque page Hero.
                            heroCarteAppleTV(estSplit: estSplit)
                                .padding(.horizontal, -16)
                                .offset(y: -distanceTirageHero)
                                // Les pages restent sous la barre compacte (z3) ; le swipe ne change que leur rendu.
                                .zIndex(1)
                        } else if !rechercheActive {
                            heroCarteAppleTV(estSplit: estSplit)
                                .padding(.horizontal, -16)
                                .offset(y: -distanceTirageHero)
                                .zIndex(1)
                        }

                        bannieresPrioritaires(estSplit: estSplit)

                        if liste.isEmpty {
                            etatVideListe
                                .padding(.top, 6)
                        } else if tri == .eta {
                            ForEach(sectionsParEcheance, id: \.groupe.id) { section in
                                enteteSection(
                                    section.groupe.rawValue,
                                    compteur: section.items.count,
                                    afficherTri: section.groupe == sectionsParEcheance.first?.groupe
                                )
                                .padding(.top, section.groupe == sectionsParEcheance.first?.groupe ? 4 : 10)

                                ForEach(section.items) { item in
                                    ligneColis(item, estSplit: estSplit)
                                }
                            }
                        } else {
                            enteteSection(
                                recherche.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Tous vos colis" : "Résultats",
                                compteur: liste.count,
                                afficherTri: true
                            )
                            .padding(.top, 4)

                            if dynamicTypeSize.isAccessibilitySize {
                                LazyVStack(alignment: .leading, spacing: 14) {
                                    ForEach(Array(liste.enumerated()), id: \.element.id) { index, item in
                                        Button {
                                            withAnimation(animKargo) {
                                                heroSelectedId = item.id
                                            }
                                            ouvrirColis(item.id, estSplit: estSplit)
                                        } label: {
                                            carteColis(item, estSelectionne: heroSelectedId == item.id)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .buttonStyle(CartePressionStyle())
                                        .accessibilityIdentifier("home-parcel-card-\(index)")
                                    }
                                }
                                .padding(.vertical, 4)
                                .padding(.horizontal, 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityIdentifier("home-parcel-carousel")
                            } else {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(alignment: .top, spacing: 18) {
                                        ForEach(Array(liste.enumerated()), id: \.element.id) { index, item in
                                            Button {
                                                withAnimation(animKargo) {
                                                    heroSelectedId = item.id
                                                }
                                                ouvrirColis(item.id, estSplit: estSplit)
                                            } label: {
                                                let carte = carteColis(item, estSelectionne: heroSelectedId == item.id)
                                                if sizeClass == .compact {
                                                    carte.containerRelativeFrame(.horizontal) { longueur, _ in
                                                        min((longueur - 39) / 2, 190)
                                                    }
                                                } else {
                                                    carte.frame(width: 210)
                                                }
                                            }
                                            .buttonStyle(CartePressionStyle())
                                            .accessibilityIdentifier("home-parcel-card-\(index)")
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                                .accessibilityIdentifier("home-parcel-carousel")
                                .contentMargins(.leading, 8, for: .scrollContent)
                                .contentMargins(.trailing, 8, for: .scrollContent)
                            }

                        }

                    }
                    .padding(.horizontal, 16)

                    // Donne assez de course au ScrollView pour valider la rétraction du bandeau en UI-test.
                    // Cette zone est absente de toute exécution normale de l'application.
                    if KargoRuntime.estModeUITest {
                        Color.clear
                            .frame(height: 600)
                            .accessibilityHidden(true)
                    }
                }
                // La grande carte monte jusqu'en haut ; les autres contenus passent sous l'en-tête.
                .padding(.top, rechercheActive ? 124 : 0)
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                min(max((geo.contentOffset.y + geo.contentInsets.top) / 190, 0), 1)
            } action: { _, progression in
                progressionDefilementHero = progression
                // La progression suit directement le geste : pas d'animation retardée pendant le scroll.
            }
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                max(0, -(geo.contentOffset.y + geo.contentInsets.top))
            } action: { _, tirage in
                distanceTirageHero = tirage
            }
            .contentMargins(.bottom, margeScrollBasTabBar, for: .scrollContent)
            // La Tab Bar Liquid Glass flotte au-dessus de la safe area UIKit.
            // Réduire aussi le viewport au repos pour que les cartes ne passent pas sous ses boutons.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear
                    .frame(height: max(0, margeScrollBasTabBar - 49))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .accessibilityIdentifier("home-main-scroll")
            .refreshable {
                KargoHaptics.impact(.light)
                await rafraichirDepuisAccueil()
            }

            // Barre supérieure flottante façon Apple TV (transparente sur le Hero)
            barreSuperieureFlottante
                .zIndex(3)
        }
        // Le conteneur entier démarre au bord physique supérieur : le Hero
        // remplit désormais la zone sous la Dynamic Island au lieu de laisser
        // apparaître le fond noir de la safe area.
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .top) {
            if ProcessInfo.processInfo.arguments.contains("--screenshot-live-activity") {
                Button("Démarrer la capture Dynamic Island") {
                    Task { await preparerLiveActivityCapture() }
                }
                .accessibilityIdentifier("start-live-activity-capture")
                .padding(.top, 112)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .animation(animKargo, value: liste.map(\.id))
        .animation(animKargo, value: tri)
        .animation(animKargo, value: afficherRecherche)
    }

    // MARK: - Barre supérieure flottante (titre Kargo + actions circulaires sobres)

    private var barreSuperieureFlottante: some View {
        let progression = rechercheActive ? 0 : progressionDefilementHero
        return HStack(alignment: .center, spacing: sizeClass == .compact ? 6 : 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Accueil")
                        .font(.system(size: 34, weight: .bold, design: .default))
                        .foregroundStyle(KargoPalette.encre)
                        .tracking(-0.75)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(0)
                        .accessibilityIdentifier("home-header-title")
                        .accessibilityHidden(!KargoScrollChrome.estAccessible(progression))
                    if actualisationEnCours {
                        ProgressView()
                            .controlSize(.small)
                            .tint(KargoPalette.bleuApple)
                            .accessibilityLabel("Actualisation en cours")
                            .transition(.opacity)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                if sizeClass == .regular {
                    HStack(spacing: 6) {
                        Text("VOTRE SUIVI EN UN REGARD")
                            .font(.system(size: 9, weight: .semibold, design: .default))
                            .tracking(0.55)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        pastilleServeur
                    }
                }
            }

            Spacer(minLength: 8)

            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    if store.gmailConnecte {
                    Button {
                        Task { await lancerApercuGmail() }
                    } label: {
                        Group {
                            if store.enSyncGmail {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: gmailErreur == nil ? "envelope.fill" : "exclamationmark.envelope.fill")
                                    .font(.system(size: 18, weight: .medium))
                            }
                        }
                        .foregroundStyle(gmailErreur == nil ? KargoPalette.encre : KargoPalette.ambre)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .background {
                        Circle().fill(KargoPalette.surfaceCalme.opacity(0.94)).frame(width: 38, height: 38)
                    }
                    .overlay {
                        Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75).frame(width: 38, height: 38)
                    }
                    .shadow(color: KargoPalette.noir.opacity(0.045), radius: 5, y: 2)
                    .disabled(store.enSyncGmail)
                    .accessibilityLabel("Synchroniser Gmail")
                }

                NavigationLink {
                    StatsView()
                } label: {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(KargoPalette.encre)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .background {
                    Circle().fill(KargoPalette.surfaceCalme.opacity(0.94)).frame(width: 38, height: 38)
                }
                .overlay {
                    Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75).frame(width: 38, height: 38)
                }
                .shadow(color: KargoPalette.noir.opacity(0.045), radius: 5, y: 2)
                .accessibilityLabel("Statistiques")

                Button {
                    KargoHaptics.selection()
                    withAnimation(KargoAnim.interaction(reduceMotion)) {
                        if afficherRecherche {
                            recherche = ""
                            afficherRecherche = false
                            champRechercheActif = false
                        } else {
                            afficherRecherche = true
                            champRechercheActif = true
                        }
                    }
                } label: {
                    Image(systemName: afficherRecherche ? "xmark" : "magnifyingglass")
                        .font(.system(size: 15, weight: .medium))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(KargoPalette.encre)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .background {
                    Circle().fill(KargoPalette.surfaceCalme.opacity(0.94)).frame(width: 38, height: 38)
                }
                .overlay {
                    Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75).frame(width: 38, height: 38)
                }
                .shadow(color: KargoPalette.noir.opacity(0.045), radius: 5, y: 2)
                .accessibilityLabel(afficherRecherche ? "Fermer la recherche" : "Rechercher")

                Button {
                    KargoHaptics.impact(.light)
                    numeroPreRempliAjout = ""
                    afficherAjout = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(KargoPalette.encre)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                    .background(KargoPalette.surfaceCalme.opacity(0.94), in: Circle())
                    .overlay(Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75))
                    .shadow(color: KargoPalette.noir.opacity(0.045), radius: 5, y: 2)
                    .accessibilityLabel("Ajouter un colis")
                    .contextMenu {
                        Button {
                            numeroPreRempliAjout = ""
                            afficherAjout = true
                        } label: {
                            Label("Ajouter un numéro", systemImage: "plus")
                        }
                        if store.gmailConnecte {
                            Button {
                                Task { await lancerApercuGmail() }
                            } label: {
                                Label("Scanner Gmail", systemImage: "envelope")
                            }
                        }
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
        }
        .padding(.horizontal, sizeClass == .compact ? 10 : 16)
        // Le parent s'étend sous la safe area ; on la réintroduit uniquement
        // pour conserver le titre et les actions sous la Dynamic Island.
        .safeAreaPadding(.top)
        .padding(.top, sizeClass == .compact ? 44 : 12)
        .padding(.bottom, sizeClass == .compact ? 6 : 8)
        .opacity(KargoScrollChrome.opacity(progression))
        .offset(y: KargoScrollChrome.offset(progression))
        .allowsHitTesting(KargoScrollChrome.estInteractif(progression))
        .accessibilityHidden(!KargoScrollChrome.estAccessible(progression))
    }

    private var barreRechercheOuverte: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextField("Nom, n°, boutique, lieu, code PIN…", text: $recherche)
                .font(.subheadline)
                .focused($champRechercheActif)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !recherche.isEmpty {
                Button {
                    recherche = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Effacer la recherche")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .kargoContentCard(cornerRadius: KargoRayon.secondaire)
        .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
    }

    // MARK: - Hero Carte MapKit plein écran façon Apple TV avec fondu dégradé

    @ViewBuilder
    private func heroCarteAppleTV(estSplit: Bool) -> some View {
        let items = colisHero
        if !items.isEmpty {
            let total = items.count
            VStack(spacing: 0) {
                GeometryReader { viewport in
                    ZStack(alignment: .bottom) {
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 0) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { idx, c in
                                    let estPageActive = (heroSelectedId ?? items.first?.id) == c.id
                                    heroSwipeTransition(
                                        KargoHeroMapPage(
                                            colis: c,
                                            index: idx,
                                            total: total,
                                            hauteur: hauteurHero,
                                            estSelectionnee: estPageActive,
                                            rafraichissementEnCours: actualisationEnCours,
                                            afficherApercu: heroApercuColisActifs,
                                            onOuvrir: { ouvrirColis(c.id, estSplit: estSplit) }
                                        )
                                    )
                                    .frame(width: viewport.size.width, height: hauteurHero)
                                    .id(c.id)
                                    .accessibilityElement(children: .contain)
                                    .accessibilityIdentifier("hero-card-\(idx)")
                                }
                            }
                            .scrollTargetLayout()
                        }
                        .scrollIndicators(.hidden)
                        .scrollTargetBehavior(.paging)
                        .scrollPosition(id: $heroSelectedId)
                        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                        .frame(width: viewport.size.width, height: hauteurHero + KargoHeroRaccordBas.debord)
                        .accessibilityIdentifier("hero-carousel")

                        if total > 1 {
                            HStack(spacing: 4) {
                                    ForEach(0..<total, id: \.self) { page in
                                        Capsule().fill(Color.white.opacity(page == heroIndexCourant ? 0.95 : 0.25))
                                            .frame(width: page == heroIndexCourant ? 16 : 6, height: 3)
                                    }
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(heroIndexCourant + 1)/\(total)")
                                .accessibilityIdentifier("hero-counter")
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(.black.opacity(0.30), in: Capsule())
                            .padding(.bottom, 12 + KargoHeroRaccordBas.debord)
                        }
                    }
                    .frame(width: viewport.size.width, height: hauteurHero + KargoHeroRaccordBas.debord)
                    .clipped()
                }
                // La page conserve sa hauteur Hero; le viewport finit à H+10, exactement au début
                // de la bannière suivante après le VStack spacing 10 : ni panneau ni bannière recouverts.
                // Les CTA et la pagination restent dans la fenêtre horizontale fixe.
                .frame(maxWidth: .infinity)
                .frame(height: hauteurHero + KargoHeroRaccordBas.debord)
                .clipped()
            }
            .padding(.bottom, -KargoHeroRaccordBas.debord)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("PROCHAINE LIVRAISON")
                    .font(.caption2.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Text("Rien en route pour l'instant")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(KargoPalette.encre)
                Text("Ajoute un numéro de suivi ou synchronise Gmail : ta carte de suivi en direct s'affichera ici.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .kargoContentCard(cornerRadius: KargoRayon.primaire)
            .padding(.horizontal, 16)
            .padding(.top, 118)
            .padding(.bottom, 14)
        }
    }

    // MARK: - Bannières prioritaires

    @ViewBuilder
    private func bannieresPrioritaires(estSplit: Bool) -> some View {
        if store.aDesDemos {
            banniereDemos
                .padding(.bottom, 8)
        }

        if lienPressePapiersDetecte {
            HStack(spacing: 8) {
                Image(systemName: "link.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KargoPalette.encre)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lien de suivi dans le presse-papiers")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("Colle-le en 1 tap sans quitter l'accueil")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                PasteButton(payloadType: String.self) { items in
                    guard let texte = items.first?.trimmingCharacters(in: .whitespacesAndNewlines), !texte.isEmpty else { return }
                    traiterContenuPressePapiers(texte)
                }
                .labelStyle(.titleOnly)
                .buttonBorderShape(.capsule)
                .tint(KargoPalette.accent)

                Button {
                    withAnimation(KargoAnim.interaction(reduceMotion)) {
                        lienPressePapiersDetecte = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ignorer le lien détecté")
            }
            .padding(.leading, 14)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .kargoContentCard(cornerRadius: KargoRayon.secondaire)
            .transition(.move(edge: .top).combined(with: .opacity))
        }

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
            .kargoContentCard(cornerRadius: KargoRayon.secondaire)
        }

        if store.nbIncidents > 0 {
            Button {
                KargoHaptics.impact(.light)
                if let premier = incidentsActifs.first {
                    ouvrirColis(premier.id, estSplit: estSplit)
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
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KargoPalette.carmin)
                }
                .padding(14)
                .kargoContentCard(cornerRadius: KargoRayon.secondaire)
                .overlay(
                    RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous)
                        .strokeBorder(KargoPalette.carmin.opacity(0.32), lineWidth: 0.9)
                )
            }
            .buttonStyle(.plain)
        }

        if nbRetractationUrgents > 0 {
            Button {
                KargoHaptics.selection()
                if let urgent = retractationsUrgentes.first {
                    ouvrirColis(urgent.id, estSplit: estSplit)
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
                .kargoContentCard(cornerRadius: KargoRayon.secondaire)
            }
            .buttonStyle(CartePressionStyle())
        }
    }

    // MARK: - En-tête de section & États

    private func enteteSection(_ titre: String, compteur: Int, afficherTri: Bool = false) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(titre)
                .font(.title3.weight(.bold))
                .foregroundStyle(KargoPalette.encre)
                .tracking(-0.2)
                .accessibilityIdentifier(titre == "Tous vos colis" ? "home-parcel-section-title" : "parcel-section-title")
            Text("\(compteur)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(KargoPalette.surfaceSubtile, in: .capsule)
            Spacer()
            if afficherTri {
                Menu {
                    Picker("Trier par", selection: $tri) {
                        ForEach(TriColis.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.caption2.weight(.semibold))
                        Text(tri == .intelligent ? "Trier" : tri.rawValue)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(KargoPalette.graphite)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(KargoPalette.surfaceSubtile, in: .capsule)
                    .overlay(Capsule().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.5))
                }
                .tint(KargoPalette.accent)
                .accessibilityLabel("Trier")
            }
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 2)
    }

    private var etatVideListe: some View {
        let sansResultat = !recherche.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(KargoPalette.surfaceSubtile)
                    .frame(width: 60, height: 60)
                Image(systemName: "shippingbox")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(KargoPalette.encre)
            }
            Text(sansResultat ? "Aucun résultat" : "Aucun colis ici")
                .font(.headline)
            Text(sansResultat
                 ? "Essaie un autre terme ou efface la recherche."
                 : "Ajoute un numéro de suivi ou synchronise ta boîte Gmail.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
            Button {
                if sansResultat {
                    KargoHaptics.selection()
                    withAnimation(animKargo) {
                        recherche = ""
                        afficherRecherche = false
                        champRechercheActif = false
                    }
                } else {
                    KargoHaptics.impact(.light)
                    afficherAjout = true
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: sansResultat ? "xmark" : "plus")
                    Text(sansResultat ? "Effacer la recherche" : "Ajouter un colis")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KargoPalette.encreInverse)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(KargoPalette.encre, in: .capsule)
            }
            .buttonStyle(.plain)
            .listItemTint(KargoPalette.encreInverse)
            .accessibilityIdentifier(sansResultat ? "bouton-effacer-recherche-vide" : "bouton-ajouter-vide")
            .padding(.top, 4)
        }
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
        .kargoContentCard(cornerRadius: KargoRayon.primaire)
    }

    private var banniereDemos: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(.secondary)
            Text("Aperçu des colis actifs.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Quitter") {
                withAnimation(.snappy) { store.supprimerDemos() }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(KargoPalette.encre)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .kargoContentCard(cornerRadius: KargoRayon.secondaire)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-demo-banner")
    }

    // MARK: - Ligne & Carte de colis (monochrome architectural, haute lisibilité)

    private func ligneColis(_ item: Colis, estSplit: Bool) -> some View {
        Button {
            ouvrirColis(item.id, estSplit: estSplit)
        } label: {
            carteColis(item, estSelectionne: estSplit && splitSelectionId == item.id)
        }
        .buttonStyle(CartePressionStyle())
        .modifier(ApparitionCascade(index: liste.firstIndex(where: { $0.id == item.id }) ?? 0))
        .scrollTransition(.interactive, axis: .vertical) { content, phase in
            content
                .opacity(reduceMotion || phase.isIdentity ? 1 : 0.90)
                .scaleEffect(reduceMotion || phase.isIdentity ? 1 : 0.99)
                .blur(radius: reduceMotion || phase.isIdentity ? 0 : 0.4)
        }
        .transition(.opacity)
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
                    Label(masquerPinVerrouille ? "Copier le code PIN" : "Copier le code PIN (\(pin))", systemImage: "lock.open.fill")
                }
            }
            Button {
                UIPasteboard.general.string = item.numeroSuivi
                KargoHaptics.success()
                store.afficherBandeau("Numéro copié !")
            } label: {
                Label("Copier le n°", systemImage: "doc.on.doc")
            }
            ShareLink(item: "Suivi de \(item.nom)\nTransporteur : \(item.transporteur.nom)\nNuméro de suivi : \(item.numeroSuivi)") {
                Label("Partager le suivi", systemImage: "square.and.arrow.up")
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

    private func carteColis(_ c: Colis, estSelectionne: Bool) -> some View {
        let estGrandePolice = dynamicTypeSize.isAccessibilitySize
        let hauteurEnTete: CGFloat = estGrandePolice ? 156 : 118
        let hauteurContenu: CGFloat? = estGrandePolice ? nil : 132
        let hauteurCarte: CGFloat? = estGrandePolice ? nil : 250
        let couleurCarte = KargoPalette.couleurTransporteur(c.transporteur.id, fallback: KargoPalette.bleuApple)
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if let coordonnee = c.coordonneeActuelle {
                    Map(
                        position: .constant(.region(MKCoordinateRegion(
                            center: coordonnee,
                            span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)
                        ))),
                        interactionModes: []
                    ) {
                        Annotation("", coordinate: coordonnee, anchor: .center) {
                            KargoParcelMapMarker(
                                symbol: c.symboleVehiculeCarte,
                                accent: c.statutEffectif.couleur,
                                size: 34,
                                mode: nil,
                                animable: false
                            )
                        }
                    }
                    .mapStyle(.imagery(elevation: .flat))
                    .saturation(colorScheme == .dark ? 0.88 : 1)
                } else {
                    LinearGradient(
                        colors: [KargoPalette.surfaceCalme, KargoPalette.fond],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: c.symboleVehiculeCarte)
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(colorScheme == .dark ? KargoPalette.graphite : KargoPalette.encre.opacity(0.82))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                LinearGradient(
                    colors: [couleurCarte.opacity(colorScheme == .dark ? 0.19 : 0.13), .clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                LinearGradient(
                    colors: [
                        (colorScheme == .dark ? KargoPalette.noir : KargoHomeSurface.claireNeutre).opacity(colorScheme == .dark ? 0.20 : 0.16),
                        .clear,
                        (colorScheme == .dark ? KargoPalette.noir : KargoHomeSurface.claireNeutre).opacity(colorScheme == .dark ? 0.48 : 0.38)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack(alignment: .top) {
                    KargoCarrierMonogram(
                        transporteur: c.transporteur,
                        couleurAccent: couleurCarte,
                        taille: 27,
                        estLive: c.statutEffectif == .outForDelivery
                    )
                    .padding(7)
                    .background(KargoPalette.fondClair.opacity(0.94), in: Capsule())
                    .overlay(Capsule().strokeBorder(couleurCarte.opacity(0.52), lineWidth: 0.8))
                    Spacer(minLength: 4)
                    StatutBadge(statut: c.statutEffectif, compact: true)
                        .fixedSize(horizontal: !estGrandePolice, vertical: estGrandePolice)
                        .scaleEffect(estGrandePolice ? 1 : 0.88, anchor: .topTrailing)
                }
                .padding(9)
            }
            .frame(height: hauteurEnTete)
            .clipped()
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(KargoPalette.bordureSubtile.opacity(colorScheme == .dark ? 0.72 : 0.9))
                    .frame(height: 0.7)
            }

            VStack(alignment: .leading, spacing: 7) {
                Text(c.nom)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(colorScheme == .dark ? KargoPalette.encreAdoucie : .primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(estGrandePolice ? nil : 1)
                    .fixedSize(horizontal: false, vertical: estGrandePolice)
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                HStack(spacing: 4) {
                    Image(systemName: c.estEnPointRelais ? "mappin.and.ellipse" : "location.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(c.lieuExactAffiche.isEmpty ? c.marchand : c.lieuExactAffiche)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(estGrandePolice ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }

                if estGrandePolice {
                    VStack(alignment: .leading, spacing: 4) {
                        if c.estDisponibleRetrait {
                            Text("Statut · À retirer")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(c.statutEffectif.couleur)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if let eta = c.compteAReboursETA {
                            Text("Livraison · \(eta)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(c.statutEffectif == .exception ? KargoPalette.carmin : (colorScheme == .dark ? KargoPalette.graphite : KargoPalette.encre))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    HStack(spacing: 4) {
                        Spacer(minLength: 3)
                        if c.estDisponibleRetrait {
                            Text("À retirer")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(c.statutEffectif.couleur)
                                .lineLimit(1)
                        } else if let eta = c.compteAReboursETA {
                            Text(eta)
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(c.statutEffectif == .exception ? KargoPalette.carmin : (colorScheme == .dark ? KargoPalette.graphite : KargoPalette.encre))
                                .lineLimit(1)
                        }
                    }
                }

                if let pin = c.codeRetrait, !pin.isEmpty, !masquerPinVerrouille {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.open.fill")
                        Text(pin)
                    }
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                } else if !estGrandePolice {
                    Color.clear
                        .frame(height: 14)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: hauteurContenu, alignment: .topLeading)
        }
        .background(colorScheme == .dark ? KargoPalette.surfaceCalme : KargoHomeSurface.claireNeutre)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(estSelectionne ? couleurCarte.opacity(0.88) : couleurCarte.opacity(colorScheme == .dark ? 0.42 : 0.34), lineWidth: estSelectionne ? 1.5 : 0.8)
        )
        .shadow(color: .black.opacity(estSelectionne ? 0.22 : 0.12), radius: estSelectionne ? 14 : 8, y: 4)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: hauteurCarte, alignment: .topLeading)
    }

    // MARK: - Gmail & Pastille état moteur / serveur

    private func lancerApercuGmail() async {
        guard !store.enSyncGmail else { return }
        gmailErreur = nil
        do {
            let scan = try await store.analyserGmail(days: 45)
            gmailCandidats = scan.parcels
            gmailScanned = scan.scanned
            afficherApercuGmail = true
        } catch {
            KargoHaptics.error()
            gmailErreur = error.localizedDescription
            afficherAlerteGmail = true
        }
    }

    /// Détecte sans jamais déclencher la bannière système iOS (« Collé depuis… ») si un lien web est copié.
    private func detecterPressePapiersSilencieusement() async {
        guard !KargoRuntime.estModeUITest else { return }
        let currentCount = UIPasteboard.general.changeCount
        guard currentCount != dernierChangeCountPressePapiers else { return }
        dernierChangeCountPressePapiers = currentCount
        do {
            let patterns = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Set<UIPasteboard.DetectionPattern>, Error>) in
                UIPasteboard.general.detectPatterns(for: [.probableWebURL]) { result in
                    continuation.resume(with: result)
                }
            }
            guard currentCount == UIPasteboard.general.changeCount,
                  currentCount == dernierChangeCountPressePapiers else { return }
            let hasURL = patterns.contains(.probableWebURL)
            withAnimation(KargoAnim.interaction(reduceMotion)) {
                lienPressePapiersDetecte = hasURL
            }
        } catch {
            guard currentCount == dernierChangeCountPressePapiers else { return }
            lienPressePapiersDetecte = false
        }
    }

    private func traiterContenuPressePapiers(_ texte: String) {
        lienPressePapiersDetecte = false
        let extrait = Transporteur.extraireDepuisTexteOuURL(texte)
        let code = Transporteur.normaliser(extrait.numero)
        if code.count >= 8 && !GmailEmailParser.looksLikeFalsePositive(code) && !store.estDejaSuivi(code) {
            numeroPreRempliAjout = texte
            afficherAjout = true
            return
        }
        let depuisEmail = GmailEmailParser.parsePastedText(texte)
        if !depuisEmail.isEmpty {
            gmailCandidats = depuisEmail
            gmailScanned = 1
            afficherApercuGmail = true
            return
        }
        numeroPreRempliAjout = texte
        afficherAjout = true
    }

    private var couleurPastille: Color {
        if !store.serveurPersonnelActive { return KargoPalette.emeraude }
        if store.authErreur { return KargoPalette.ambre }
        return store.serveurEnLigne == true ? KargoPalette.emeraude : (store.serveurEnLigne == false ? KargoPalette.ambre : Color.secondary)
    }

    private var pastilleServeur: some View {
        Button {
            KargoHaptics.selection()
            afficherEtatServeur = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: store.serveurPersonnelActive ? "server.rack" : "iphone")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(KargoPalette.encre.opacity(0.78))
                Text("\(store.colisActifs.count) en cours")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentTransition(.numericText(value: Double(store.colisActifs.count)))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(KargoPalette.surfaceCalme.opacity(0.72), in: Capsule())
        }
        .buttonStyle(.plain)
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
                Image(systemName: store.serveurEnLigne == false ? "wifi.slash" : "server.rack")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(couleurPastille)
                Text(libelleEtatServeur).font(.headline)
                Spacer(minLength: 8)
                if !store.serveurPersonnelActive {
                    Text("Kargo 2.1")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(KargoPalette.surfaceSubtile, in: .capsule)
                } else if let route = store.routeServeurActive {
                    Text(route)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(KargoPalette.surfaceSubtile, in: .capsule)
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
                            .foregroundStyle(.primary)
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
}

// MARK: - Page individuelle du Hero Carte MapKit façon Apple TV

struct KargoHeroAnimationState: Equatable {
    let progression: Double
    let opaciteGlobale: Double
    let pulseArrivee: Double
    let phaseHaloSeul: Double
}

/// Géométrie et courbe temporelle fondue du trajet traversé par un colis sur le Hero Map.
enum KargoHeroRouteGeometry {
    static func animationAutorisee(
        estSelectionnee: Bool,
        sceneActive: Bool,
        reduceMotion: Bool,
        estUITest: Bool,
        nombrePoints: Int
    ) -> Bool {
        estSelectionnee && sceneActive && !reduceMotion && !estUITest
            && nombrePoints >= 2
    }

    /// Masque le repère livreur si sa position recouvre déjà le colis ou le relais.
    static func positionLivreurDistincte(
        gps: CLLocationCoordinate2D?,
        procheDe reperes: [CLLocationCoordinate2D?],
        rayonMinMetres: CLLocationDistance = 60
    ) -> CLLocationCoordinate2D? {
        guard let gps, estCoordonneeValide(gps), rayonMinMetres.isFinite, rayonMinMetres >= 0 else { return nil }
        let recouvreUnRepere = reperes.compactMap { $0 }
            .filter { estCoordonneeValide($0) }
            .contains { distance(gps, $0) <= rayonMinMetres }
        return recouvreUnRepere ? nil : gps
    }

    /// Rend un GPS admissible uniquement si le statut affiche effectivement le repère livreur.
    static func positionLivreurRecenteVisible(
        suiviVisible: Bool,
        gps: CLLocationCoordinate2D?,
        dernierePosition: Date?,
        maintenant: Date = Date()
    ) -> CLLocationCoordinate2D? {
        guard suiviVisible,
              let gps,
              estCoordonneeValide(gps),
              let dernierePosition else { return nil }
        let age = maintenant.timeIntervalSince(dernierePosition)
        return age >= 0 && age <= 20 * 60 ? gps : nil
    }

    /// Garde le pin GPS distinct pendant l'animation, sauf quand le marqueur mobile le recouvre.
    static func positionLivreurVisibleSansDoublon(
        gps: CLLocationCoordinate2D?,
        positionAnimee: CLLocationCoordinate2D?,
        opaciteAnimation: Double,
        rayonMinMetres: CLLocationDistance = 60
    ) -> CLLocationCoordinate2D? {
        guard let gps, estCoordonneeValide(gps), rayonMinMetres.isFinite, rayonMinMetres >= 0 else { return nil }
        guard opaciteAnimation.isFinite, opaciteAnimation > 0,
              let positionAnimee, estCoordonneeValide(positionAnimee) else { return gps }
        return distance(gps, positionAnimee) <= rayonMinMetres ? nil : gps
    }

    static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge1 > edge0 else { return x >= edge1 ? 1.0 : 0.0 }
        let t = min(max((x - edge0) / (edge1 - edge0), 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    /// Garde un segment continu de scans connus; le relais reste une annotation distincte.
    /// Le GPS récent peut ancrer un suffixe de scans, jamais fabriquer un segment direct vers le relais.
    static func pointsParcours(pour colis: Colis) -> [CLLocationCoordinate2D] {
        let points = colis.etapes
            .sorted { $0.date < $1.date }
            .compactMap(\.coordonnee)
            .filter { estCoordonneeValide($0) }

        let gpsRecent = positionLivreurRecenteVisible(
            suiviVisible: colis.afficheSuiviLivreur,
            gps: colis.suiviLivreur?.coordonnee,
            dernierePosition: colis.suiviLivreur?.dernierePositionDate
        )
        let positionCourante: CLLocationCoordinate2D? = {
            guard let position = gpsRecent ?? colis.coordonneeActuelle,
                  estCoordonneeValide(position) else { return nil }
            if gpsRecent == nil,
               let relais = colis.coordonneePointRelais,
               estCoordonneeValide(relais),
               distance(position, relais) <= 120 {
                return nil
            }
            return position
        }()
        guard !points.isEmpty || positionCourante != nil else {
            return []
        }
        guard let reference = positionCourante ?? points.last else { return [] }

        let rayonLocal: CLLocationDistance = 90_000
        var segment: [CLLocationCoordinate2D]
        if points.isEmpty {
            segment = [reference]
        } else if let plusProche = points.indices.min(by: {
            distance(points[$0], reference) < distance(points[$1], reference)
        }), distance(points[plusProche], reference) <= rayonLocal {
            var debut = plusProche
            while debut > 0,
                  distance(points[debut - 1], reference) <= rayonLocal,
                  distance(points[debut - 1], points[debut]) <= rayonLocal {
                debut -= 1
            }
            var fin = plusProche
            while fin + 1 < points.count,
                  distance(points[fin + 1], reference) <= rayonLocal,
                  distance(points[fin], points[fin + 1]) <= rayonLocal {
                fin += 1
            }
            segment = Array(points[debut...fin])
        } else {
            segment = [reference]
        }

        if let gpsRecent {
            let presentation = RouteColisPresentation(
                route: segment,
                positionGPS: gpsRecent
            )
            if presentation.restant.count >= 2 { return presentation.restant }
        }
        return segment
    }

    private static func estCoordonneeValide(_ point: CLLocationCoordinate2D) -> Bool {
        (-90.0...90.0).contains(point.latitude)
            && (-180.0...180.0).contains(point.longitude)
            && !(abs(point.latitude) < 0.0001 && abs(point.longitude) < 0.0001)
    }

    private static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    /// Interpole uniquement entre des coordonnées connues; aucun arc de route n'est fabriqué.
    static func interpolerCourbe(
        points: [CLLocationCoordinate2D],
        echantillonsParSegment: Int = 24
    ) -> [CLLocationCoordinate2D] {
        guard points.count >= 2 else { return points }
        let steps = max(4, echantillonsParSegment)
        var resultat: [CLLocationCoordinate2D] = []
        resultat.reserveCapacity((points.count - 1) * steps + 1)

        for i in 0..<(points.count - 1) {
            let a = points[i]
            let b = points[i + 1]
            let startIdx = (i == 0) ? 0 : 1
            for s in startIdx...steps {
                let t = Double(s) / Double(steps)
                resultat.append(CLLocationCoordinate2D(
                    latitude: a.latitude + (b.latitude - a.latitude) * t,
                    longitude: a.longitude + (b.longitude - a.longitude) * t
                ))
            }
        }
        return resultat
    }

    static func longueursCumulees(_ points: [CLLocationCoordinate2D]) -> [Double] {
        guard points.count >= 2 else { return points.isEmpty ? [] : [0.0] }
        var cum: [Double] = [0.0]
        cum.reserveCapacity(points.count)
        var total = 0.0
        for i in 1..<points.count {
            total += hypot(points[i].latitude - points[i - 1].latitude, points[i].longitude - points[i - 1].longitude)
            cum.append(total)
        }
        guard total > 1e-9 else {
            return points.indices.map { Double($0) / Double(points.count - 1) }
        }
        return cum.map { $0 / total }
    }

    static func point(sur courbe: [CLLocationCoordinate2D], a t: Double) -> CLLocationCoordinate2D? {
        point(sur: courbe, longueursCumulees: longueursCumulees(courbe), a: t)
    }

    /// Orientation du colis sur la tangente locale du trajet (nord = 0°, est = 90°).
    static func angle(sur courbe: [CLLocationCoordinate2D], a t: Double) -> Double {
        guard courbe.count >= 2 else { return 0 }
        let cum = longueursCumulees(courbe)
        let cible = min(max(t, 0.0), 1.0)
        var index = 1
        while index < cum.count - 1 && cum[index] < cible { index += 1 }
        let avant = courbe[max(0, index - 1)]
        let apres = courbe[min(courbe.count - 1, index + 1)]
        let latitudeMoyenne = (avant.latitude + apres.latitude) * 0.5 * .pi / 180
        let deltaEst = (apres.longitude - avant.longitude) * cos(latitudeMoyenne)
        let deltaNord = apres.latitude - avant.latitude
        guard abs(deltaEst) + abs(deltaNord) > 1e-10 else { return 0 }
        return atan2(deltaEst, deltaNord)
    }

    static func point(
        sur courbe: [CLLocationCoordinate2D],
        longueursCumulees cum: [Double],
        a t: Double
    ) -> CLLocationCoordinate2D? {
        guard !courbe.isEmpty else { return nil }
        if courbe.count == 1 { return courbe[0] }
        let clamped = min(max(t, 0.0), 1.0)
        if clamped <= 0.0 { return courbe.first }
        if clamped >= 1.0 { return courbe.last }
        guard cum.count == courbe.count else {
            return point(sur: courbe, longueursCumulees: longueursCumulees(courbe), a: t)
        }

        for i in 1..<cum.count {
            if cum[i] >= clamped {
                let segLen = cum[i] - cum[i - 1]
                let local = segLen > 1e-9 ? (clamped - cum[i - 1]) / segLen : 0.0
                let a = courbe[i - 1]
                let b = courbe[i]
                return CLLocationCoordinate2D(
                    latitude: a.latitude + (b.latitude - a.latitude) * local,
                    longitude: a.longitude + (b.longitude - a.longitude) * local
                )
            }
        }
        return courbe.last
    }

    /// Extrait la sous-courbe continue entre tDebut et tFin (0...1) avec extrémités interpolées au sous-pixel.
    static func tranche(
        courbe: [CLLocationCoordinate2D],
        de tDebut: Double,
        a tFin: Double
    ) -> [CLLocationCoordinate2D] {
        tranche(courbe: courbe, longueursCumulees: longueursCumulees(courbe), de: tDebut, a: tFin)
    }

    static func tranche(
        courbe: [CLLocationCoordinate2D],
        longueursCumulees cum: [Double],
        de tDebut: Double,
        a tFin: Double
    ) -> [CLLocationCoordinate2D] {
        guard courbe.count >= 2 else { return [] }
        let start = min(max(tDebut, 0.0), 1.0)
        let end = min(max(tFin, 0.0), 1.0)
        guard end - start > 0.002 else { return [] }
        guard cum.count == courbe.count else {
            return tranche(courbe: courbe, longueursCumulees: longueursCumulees(courbe), de: tDebut, a: tFin)
        }

        var out: [CLLocationCoordinate2D] = []
        out.reserveCapacity(courbe.count)

        if let pStart = point(sur: courbe, longueursCumulees: cum, a: start) {
            out.append(pStart)
        }
        for i in 1..<(courbe.count - 1) {
            if cum[i] > start + 0.0005 && cum[i] < end - 0.0005 {
                out.append(courbe[i])
            }
        }
        if let pEnd = point(sur: courbe, longueursCumulees: cum, a: end) {
            out.append(pEnd)
        }
        return out.count >= 2 ? out : []
    }

    /// Calcule un cycle continu soyeux et fondu (apparition douce → trajet traversé → halo d'arrivée → fondu de sortie).
    static func etatAnimationFondue(temps: TimeInterval, dureeCycle: TimeInterval = 8.4) -> KargoHeroAnimationState {
        let d = max(dureeCycle, 1.0)
        let brut = temps.truncatingRemainder(dividingBy: d)
        let u = (brut < 0 ? brut + d : brut) / d

        // Déplacement continu sur la route confirmée, puis courte pause à l'arrivée.
        // La majeure partie du cycle est consacrée au mouvement pour éviter l'effet de saut.
        let tLineaire = min(max((u - 0.045) / 0.82, 0.0), 1.0)
        let progression = smoothstep(0.0, 1.0, tLineaire)

        // Entrée douce, maintien du trajet complet, puis fondu avant le cycle suivant.
        let fonduEntree = smoothstep(0.0, 0.10, u)
        let fonduSortie = 1.0 - smoothstep(0.94, 0.999, u)
        let opaciteGlobale = fonduEntree * fonduSortie

        // Respiration du marqueur d'arrivée pendant la pause finale.
        let pulseArrivee = smoothstep(0.86, 0.91, u) * (1.0 - smoothstep(0.95, 0.995, u))

        // Pour les colis n'ayant qu'un seul point GPS, onde concentrique lente et fondue
        let phaseHaloSeul = u

        return KargoHeroAnimationState(
            progression: progression,
            opaciteGlobale: opaciteGlobale,
            pulseArrivee: pulseArrivee,
            phaseHaloSeul: phaseHaloSeul
        )
    }
}

enum KargoHeroCameraRegion {
    static func calculer(
        pointsParcours: [CLLocationCoordinate2D],
        coordonneeColis: CLLocationCoordinate2D?,
        dernierScan: CLLocationCoordinate2D?,
        relais: CLLocationCoordinate2D?,
        livreurVisible: CLLocationCoordinate2D?
    ) -> MKCoordinateRegion {
        let centre = livreurVisible ?? coordonneeColis ?? dernierScan ?? relais
        guard let centre else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 46.2, longitude: 2.4),
                span: MKCoordinateSpan(latitudeDelta: 9.0, longitudeDelta: 9.0)
            )
        }

        let focus = CLLocation(latitude: centre.latitude, longitude: centre.longitude)
        let pointsConnus = pointsParcours + [centre] + (relais.map { [$0] } ?? [])
        let pointsProches = pointsConnus.filter { point in
            CLLocation(latitude: point.latitude, longitude: point.longitude).distance(from: focus) <= 90_000
        }
        if pointsProches.count >= 2 {
            let lats = pointsProches.map(\.latitude)
            let lons = pointsProches.map(\.longitude)
            if let minLat = lats.min(), let maxLat = lats.max(), let minLon = lons.min(), let maxLon = lons.max() {
                let latDelta = min(max(max(abs(maxLat - centre.latitude), abs(centre.latitude - minLat)) * 2.35, 0.22), 2.4)
                let lonDelta = min(max(max(abs(maxLon - centre.longitude), abs(centre.longitude - minLon)) * 2.35, 0.22), 3.2)
                return MKCoordinateRegion(
                    center: centre,
                    span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
                )
            }
        }
        return MKCoordinateRegion(
            center: centre,
            span: MKCoordinateSpan(latitudeDelta: 1.15, longitudeDelta: 1.44)
        )
    }
}

private struct KargoHeroMapPage: View {
    let colis: Colis
    let index: Int
    let total: Int
    let hauteur: CGFloat
    let estSelectionnee: Bool
    let rafraichissementEnCours: Bool
    let afficherApercu: Bool
    let onOuvrir: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var debutCycle: Date = Date()
    @State private var geometrieCachee: GeometrieParcoursHero?
    @State private var positionCarteHero: MapCameraPosition = .automatic

    private struct GeometrieParcoursHero {
        let signature: String
        let points: [CLLocationCoordinate2D]
        let courbe: [CLLocationCoordinate2D]
        let cum: [Double]
    }

    private var signatureGeometrie: String {
        let signaturePoints = KargoHeroRouteGeometry.pointsParcours(pour: colis)
            .map { "\($0.latitude),\($0.longitude)" }
            .joined(separator: ";")
        return "\(colis.id.uuidString)-\(colis.statutEffectif.rawValue)-\(signaturePoints)"
    }

    private func construireGeometrie() -> GeometrieParcoursHero {
        let pts = KargoHeroRouteGeometry.pointsParcours(pour: colis)
        let courbe = KargoHeroRouteGeometry.interpolerCourbe(points: pts, echantillonsParSegment: 24)
        let cum = KargoHeroRouteGeometry.longueursCumulees(courbe)
        return GeometrieParcoursHero(signature: signatureGeometrie, points: pts, courbe: courbe, cum: cum)
    }

    private var geometrieActive: GeometrieParcoursHero {
        if let c = geometrieCachee, c.signature == signatureGeometrie {
            return c
        }
        return construireGeometrie()
    }

    private var pointsParcours: [CLLocationCoordinate2D] {
        geometrieActive.points
    }

    private var animerParcours: Bool {
        KargoHeroRouteGeometry.animationAutorisee(
            estSelectionnee: estSelectionnee,
            sceneActive: scenePhase == .active,
            reduceMotion: reduceMotion,
            estUITest: KargoRuntime.estModeUITest,
            nombrePoints: pointsParcours.count
        )
    }

    private var coordonneeAnimation: CLLocationCoordinate2D? {
        if animerParcours { return pointsParcours.last ?? colis.coordonneeActuelle }
        return colis.coordonneeActuelle ?? pointsParcours.last
    }

    private var coordonneeLivreurDistincte: CLLocationCoordinate2D? {
        let gpsRecent = KargoHeroRouteGeometry.positionLivreurRecenteVisible(
            suiviVisible: colis.afficheSuiviLivreur,
            gps: colis.suiviLivreur?.coordonnee,
            dernierePosition: colis.suiviLivreur?.dernierePositionDate
        )
        return KargoHeroRouteGeometry.positionLivreurDistincte(
            gps: gpsRecent,
            procheDe: [colis.coordonneeActuelle, coordonneeRelaisAffichee]
        )
    }

    private var coordonneeRelaisAffichee: CLLocationCoordinate2D? {
        guard colis.statutEffectif == .outForDelivery
                || colis.statutEffectif == .readyForPickup
                || colis.aUnCodeRetrait,
              let relais = colis.coordonneePointRelais,
              (-90.0...90.0).contains(relais.latitude),
              (-180.0...180.0).contains(relais.longitude),
              !(abs(relais.latitude) < 0.0001 && abs(relais.longitude) < 0.0001) else { return nil }
        return relais
    }

    private var regionCarteHero: MKCoordinateRegion {
        // Cadrer la zone récente autour du colis, plutôt que l’itinéraire international complet.
        let dernierScan = colis.etapes.sorted { $0.date > $1.date }.first(where: { $0.coordonnee != nil })?.coordonnee
        return KargoHeroCameraRegion.calculer(
            pointsParcours: pointsParcours,
            coordonneeColis: colis.coordonneeActuelle,
            dernierScan: dernierScan,
            relais: coordonneeRelaisAffichee,
            livreurVisible: coordonneeLivreurDistincte
        )
    }

    private var ligneEyebrow: String {
        let statut = colis.statut.libelle.uppercased()
        if colis.statut == .outForDelivery, let arrets = colis.suiviLivreur?.arretsRestants {
            return "\(statut) · \(arrets) ARRÊT\(arrets > 1 ? "S" : "")"
        }
        let lieu = colis.lieuExactAffiche.trimmingCharacters(in: .whitespacesAndNewlines)
        if !lieu.isEmpty {
            let court = lieu.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? lieu
            return "\(statut) · \(court.uppercased())"
        }
        return statut
    }

    private var elementsMetadonnees: [String] {
        let transporteur = colis.transporteur.nom
        var parts: [String] = []
        if !contientLibelle(transporteur, dans: colis.nom) {
            parts.append(transporteur)
        }
        if !colis.marchand.isEmpty
            && !contientLibelle(colis.marchand, dans: transporteur)
            && !contientLibelle(colis.marchand, dans: colis.nom) {
            parts.append(colis.marchand)
        }
        if let creneau = colis.suiviLivreur?.creneau, !creneau.isEmpty {
            parts.append(creneau)
        } else if let eta = colis.compteAReboursETA {
            parts.append(eta)
        }
        return parts
    }

    private func contientLibelle(_ libelle: String, dans texte: String) -> Bool {
        let locale = Locale.current
        let jetons: (String) -> [String] = { valeur in
            valeur
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
                .map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale) }
        }
        let motsTexte = jetons(texte)
        let motsLibelle = jetons(libelle)
        guard !motsLibelle.isEmpty, motsTexte.count >= motsLibelle.count else { return false }

        for debut in 0...(motsTexte.count - motsLibelle.count) {
            if motsTexte[debut..<(debut + motsLibelle.count)].elementsEqual(motsLibelle) {
                return true
            }
        }
        return false
    }

    private var ligneMetadonnees: String {
        elementsMetadonnees.joined(separator: " · ")
    }

    private var libelleAccessibleCarteHero: String {
        ["Carte de \(colis.nom)", ligneEyebrow, ligneMetadonnees]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    private var libelleAccessibleColisHero: String {
        [colis.nom, ligneMetadonnees]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    private var couleurTrajetHero: Color {
        KargoPalette.graphite
    }

    private var couleurTitreHero: Color {
        colorScheme == .dark ? KargoPalette.encreAdoucie : KargoPalette.encre
    }

    private var couleurSecondaireHero: Color {
        colorScheme == .dark ? KargoPalette.graphite : KargoPalette.encre.opacity(0.82)
    }

    private var couleurStatutHero: Color {
        colorScheme == .dark ? KargoPalette.graphite : KargoPalette.encre.opacity(0.94)
    }

    @ViewBuilder
    private func carteLiveHero(geom: GeometrieParcoursHero) -> some View {
        let courbe = geom.courbe
        let couleurTrace = couleurTrajetHero

        // MapKit reste monté et immuable pendant le cycle : seul le Canvas
        // et le marqueur du colis sont recalculés à 20 images/s.
        MapReader { proxy in
            ZStack {
                Map(position: $positionCarteHero, interactionModes: []) {
                    if courbe.count >= 2 {
                        MapPolyline(coordinates: courbe)
                            .stroke(
                                couleurTrace.opacity(colorScheme == .dark ? 0.14 : 0.12),
                                style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round)
                            )
                    }

                    if let coord = coordonneeAnimation, !(animerParcours && courbe.count >= 2) {
                        let estAuRelais = coordonneeRelaisAffichee.map {
                            CLLocation(latitude: coord.latitude, longitude: coord.longitude)
                                .distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) <= 30
                        } ?? false
                        let estAuLivreur = coordonneeLivreurDistincte.map {
                            CLLocation(latitude: coord.latitude, longitude: coord.longitude)
                                .distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) <= 60
                        } ?? false
                        if !estAuRelais && !estAuLivreur {
                            Annotation("", coordinate: coord, anchor: .center) {
                                KargoParcelMapMarker(
                                    symbol: colis.symboleVehiculeCarte,
                                    accent: .white,
                                    selected: estSelectionnee,
                                    size: 36,
                                    mode: colis.modeTransportCarte,
                                    animable: animerParcours
                                )
                            }
                        }
                    }

                    if let relais = coordonneeRelaisAffichee {
                        Annotation("Point relais", coordinate: relais, anchor: .bottom) {
                            KargoParcelMapMarker(
                                symbol: "mappin.and.ellipse",
                                accent: KargoPalette.accent,
                                selected: estSelectionnee,
                                size: 34,
                                mode: nil,
                                animable: false
                            )
                            .accessibilityLabel("Point relais")
                        }
                    }

                }
                .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
                .saturation(colorScheme == .dark ? 0.88 : 1)
                // La carte du Hero doit rester strictement dans son viewport.
                // Ignorer la safe area la faisait déborder sous la Dynamic Island au repos.
                .allowsHitTesting(false)

                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animerParcours)) { context in
                    let elapsed = max(0, context.date.timeIntervalSince(debutCycle))
                    let etat = animerParcours
                        ? KargoHeroRouteGeometry.etatAnimationFondue(
                            temps: elapsed,
                            dureeCycle: colis.modeTransportCarte?.dureeCycleHero ?? 8.4
                        )
                        : KargoHeroAnimationState(progression: 1.0, opaciteGlobale: 1.0, pulseArrivee: 0.0, phaseHaloSeul: 0.0)
                    // Le rendu statique expose la route confirmée complète; seul le mode animé la révèle progressivement.
                    let t = animerParcours ? etat.progression : 1.0
                    let fondu = animerParcours ? etat.opaciteGlobale : 1.0
                    let pulse = animerParcours ? etat.pulseArrivee : 0.0
                    let progressionTrace = CGFloat(animerParcours ? min(max(t, 0), 1) : 1.0)
                    let ptVoyageur: CLLocationCoordinate2D? = {
                        guard animerParcours else { return nil }
                        if courbe.count >= 2 {
                            return KargoHeroRouteGeometry.point(sur: courbe, longueursCumulees: geom.cum, a: t)
                        }
                        return coordonneeAnimation
                    }()
                    let angleVoyageur = courbe.count >= 2 ? KargoHeroRouteGeometry.angle(sur: courbe, a: t) : 0.0

                    ZStack {
                        Canvas { context, _ in
                            guard courbe.count >= 2 else { return }
                            var cheminComplet = Path()
                            var premierPoint = true
                            for coord in courbe {
                                guard let point = proxy.convert(coord, to: .local) else { continue }
                                if premierPoint {
                                    cheminComplet.move(to: point)
                                    premierPoint = false
                                } else {
                                    cheminComplet.addLine(to: point)
                                }
                            }
                            // Révélation progressive du tracé, synchronisée avec la position du marqueur.
                            let cheminProgressif = cheminComplet.trimmedPath(from: 0, to: progressionTrace)
                            context.stroke(cheminProgressif, with: .color(couleurTrace.opacity(0.13 * fondu)),
                                style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                            context.stroke(cheminProgressif, with: .color(couleurTrace.opacity(0.90 * fondu)),
                                style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))

                            // Le véhicule animé suit uniquement cette portion locale connue.
                        }
                        .allowsHitTesting(false)

                        if let livreur = KargoHeroRouteGeometry.positionLivreurVisibleSansDoublon(
                            gps: coordonneeLivreurDistincte,
                            positionAnimee: ptVoyageur,
                            opaciteAnimation: animerParcours ? fondu : 0
                        ), let pointLivreur = proxy.convert(livreur, to: .local) {
                            KargoParcelMapMarker(
                                symbol: "box.truck.fill",
                                accent: KargoPalette.emeraude,
                                selected: false,
                                size: 34,
                                mode: .camion,
                                animable: false
                            )
                            .accessibilityLabel("Livreur, position GPS récente")
                            .position(pointLivreur)
                            .allowsHitTesting(false)
                        }

                        if let ptVoyageur, let point = proxy.convert(ptVoyageur, to: .local) {
                            KargoParcelMapMarker(
                                symbol: colis.symboleVehiculeCarte,
                                accent: .white,
                                selected: true,
                                size: 36,
                                rotationRadians: angleVoyageur,
                                mode: colis.modeTransportCarte
                            )
                            .scaleEffect(0.98 + 0.06 * pulse)
                            .opacity(fondu)
                            .position(point)
                            .allowsHitTesting(false)
                        }
                    }
                }
            }
        }
        // Ne pas reconstruire MapKit à chaque actualisation des scans/GPS : cela réinitialisait
        // son cadrage et provoquait le rognage supérieur visible après un refresh.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // 1. Carte MapKit plein écran bord à bord (style muet ultra-sobre, swipe sans blocage)
            if !pointsParcours.isEmpty || coordonneeRelaisAffichee != nil {
                if KargoRuntime.estModeUITest {
                    KargoHeroMapSnapshotView(
                        colis: colis,
                        region: regionCarteHero,
                        hauteur: hauteur,
                        positionLivreur: coordonneeLivreurDistincte
                    )
                    .allowsHitTesting(false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let geom = geometrieActive
                    carteLiveHero(geom: geom)
                    .onAppear {
                        if geometrieCachee?.signature != signatureGeometrie {
                            geometrieCachee = construireGeometrie()
                        }
                        if estSelectionnee && !rafraichissementEnCours {
                            debutCycle = Date()
                            positionCarteHero = .region(regionCarteHero)
                        }
                    }
                    .onChange(of: signatureGeometrie) { _, _ in
                        geometrieCachee = construireGeometrie()
                        if estSelectionnee && !rafraichissementEnCours {
                            debutCycle = Date()
                            withAnimation(KargoAnim.camera(reduceMotion)) {
                                positionCarteHero = .region(regionCarteHero)
                            }
                        }
                    }
                    .onChange(of: estSelectionnee) { _, selectionnee in
                        if selectionnee && !rafraichissementEnCours {
                            debutCycle = Date()
                            withAnimation(KargoAnim.camera(reduceMotion)) {
                                positionCarteHero = .region(regionCarteHero)
                            }
                        }
                    }
                    .onChange(of: rafraichissementEnCours) { _, enCours in
                        guard !enCours, estSelectionnee else { return }
                        withAnimation(KargoAnim.camera(reduceMotion)) {
                            positionCarteHero = .region(regionCarteHero)
                        }
                    }
                    .onChange(of: scenePhase) { _, phase in
                        if phase == .active && estSelectionnee { debutCycle = Date() }
                    }
                }
            } else {
                // Repli architectural sobre quand aucune coordonnée GPS n'est encore connue
                ZStack {
                    KargoPalette.fond
                    Circle()
                        .fill(couleurTrajetHero.opacity(colorScheme == .dark ? 0.20 : 0.13))
                        .frame(width: 310, height: 310)
                        .blur(radius: 34)
                        .offset(y: -76)
                    Circle()
                        .fill(KargoPalette.encre.opacity(colorScheme == .dark ? 0.045 : 0.025))
                        .frame(width: 240, height: 240)
                        .offset(y: -70)
                    VStack(spacing: 14) {
                        KargoCarrierMonogram(
                            transporteur: colis.transporteur,
                            couleurAccent: couleurTrajetHero,
                            taille: 64,
                            estLive: false
                        )
                        Image(systemName: colis.symboleVehiculeCarte)
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(couleurTrajetHero)
                            .padding(16)
                            .background(KargoPalette.surfaceCalme, in: Circle())
                            .overlay(Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.8))
                    }
                    .frame(width: 190, height: 190)
                    .offset(y: -70)
                }
                .allowsHitTesting(false)
            }

            // Tap sur la carte : ouvrir la carte détaillée centrée sur ce colis.
            Button {
                KargoHaptics.selection()
                UserDefaults.standard.set(colis.id.uuidString, forKey: "kargo_map_selected_parcel_id")
                NotificationCenter.default.post(name: .kargoOpenMap, object: colis.id)
            } label: {
                Color.clear.contentShape(Rectangle()).frame(maxWidth: .infinity).frame(height: hauteur * 0.48)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(libelleAccessibleCarteHero)
            .accessibilityHint("Ouvre la section Carte centrée sur ce colis.")
            .frame(maxHeight: .infinity, alignment: .top)

            if !pointsParcours.isEmpty || coordonneeRelaisAffichee != nil {
                Link(destination: URL(string: "https://www.apple.com/legal/internet-services/maps/terms-fr.html")!) {
                    HStack(spacing: 4) {
                        Image(systemName: "apple.logo")
                        Text("Plans")
                        Text("Mentions légales").underline()
                    }
                    .font(.system(size: 9, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)
                .accessibilityLabel("Apple Plans — mentions légales")
                .accessibilityIdentifier("hero-map-attribution")
                .padding(.leading, 16)
                .padding(.top, dynamicTypeSize.isAccessibilitySize ? 132 : 88)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            KargoPalette.heroBlend(for: colorScheme).allowsHitTesting(false)
            // 52 pt de raccord : 42 pt de fondu sur la carte, puis 10 pt sous son bord.
            // Cette couche précède le panneau compact, qui reste au premier plan.
            let fondRaccord = KargoPalette.background(for: colorScheme)
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.00),
                    .init(color: fondRaccord, location: KargoHeroRaccordBas.recouvrement / KargoHeroRaccordBas.hauteur),
                    .init(color: fondRaccord, location: 1.00)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: KargoHeroRaccordBas.hauteur)
            .offset(y: KargoHeroRaccordBas.debord)
            .allowsHitTesting(false)
            // 4. Panneau colis ancré en bas du Hero, comme une fiche Apple TV.
            VStack(alignment: .leading, spacing: 6) {
                // Résumé du Hero : statut, nom et une seule ligne de contexte.
                HStack(spacing: 6) {
                    Image(systemName: colis.statut.symbole)
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(couleurStatutHero)
                    Text(ligneEyebrow).font(.caption2.weight(.semibold)).tracking(0.55)
                        .foregroundStyle(couleurStatutHero)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.72)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(KargoPalette.surfaceCalme.opacity(0.78), in: Capsule())
                .overlay(Capsule().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.7))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Statut et situation : \(ligneEyebrow)")
                .accessibilityIdentifier("hero-status-pill")

                if dynamicTypeSize.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 8) {
                        Button(action: onOuvrir) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(colis.nom)
                                    .font(.system(.title3, design: .default, weight: .bold))
                                    .tracking(-0.3)
                                    .foregroundStyle(couleurTitreHero)
                                    .lineLimit(nil)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityIdentifier("hero-parcel-name")

                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(Array(elementsMetadonnees.enumerated()), id: \.offset) { metadata in
                                        Text(metadata.element)
                                            .font(.footnote.weight(.medium))
                                            .foregroundStyle(couleurSecondaireHero)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(libelleAccessibleColisHero)
                        .accessibilityHint("Ouvre la fiche détaillée du colis.")
                        .accessibilityIdentifier("hero-parcel-title")

                        Button(action: onOuvrir) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(couleurSecondaireHero)
                                .frame(width: 44, height: 44)
                                .background(KargoPalette.surfaceSubtile, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ouvrir les détails de \(colis.nom)")
                        .accessibilityHint("Affiche la fiche détaillée du colis.")
                    }
                } else {
                    Button(action: onOuvrir) {
                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(colis.nom)
                                    .font(.system(.title3, design: .default, weight: .bold))
                                    .tracking(-0.3)
                                    .foregroundStyle(couleurTitreHero)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityIdentifier("hero-parcel-name")

                                if !ligneMetadonnees.isEmpty {
                                    Text(ligneMetadonnees)
                                        .font(.footnote.weight(.medium))
                                        .foregroundStyle(couleurSecondaireHero)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.72)
                                }
                            }

                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(couleurSecondaireHero)
                                .frame(width: 32, height: 32)
                                .background(KargoPalette.surfaceSubtile, in: Circle())
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(libelleAccessibleColisHero)
                    .accessibilityHint("Ouvre la fiche détaillée du colis.")
                    .accessibilityIdentifier("hero-parcel-title")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            // Réserve une ligne distincte pour l’indicateur fixe du carrousel.
            .padding(.bottom, 36)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hero-compact-panel")
            .frame(maxWidth: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(colorScheme == .dark ? KargoPalette.fond.opacity(0.24) : KargoHomeSurface.claireNeutre.opacity(0.42))
                    }
            }
            .overlay {
                if colorScheme == .dark {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.8)
                }
            }
            .shadow(color: colorScheme == .dark ? KargoPalette.noir.opacity(0.10) : .clear, radius: 12, y: 4)
            .padding(.horizontal, 16)
            .opacity(afficherApercu ? 1 : 0)
            .allowsHitTesting(afficherApercu)
            .accessibilityHidden(!afficherApercu)
        }
        .frame(maxWidth: .infinity)
        .frame(height: hauteur)
        // Ne pas clipper toute la page : SwiftUI rognait la carte pendant
        // les scroll transitions et coupait les bords du MapKit.
    }
}

/// Retour tactile léger au toucher des cartes (respecte Réduire les animations).
/// Rendu Apple Plans natif via MKMapSnapshotter utilisé uniquement en mode UI-test sur simulateur headless
/// afin d'éviter la saturation Metal logiciel de 3 instances Map live simultanées tout en conservant le rendu exact.
private struct KargoHeroMapSnapshotView: View {
    let colis: Colis
    let region: MKCoordinateRegion
    let hauteur: CGFloat
    let positionLivreur: CLLocationCoordinate2D?

    @Environment(\.colorScheme) private var colorScheme
    @State private var imageRendue: UIImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                KargoPalette.fond
                if let imageRendue {
                    Image(uiImage: imageRendue)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .saturation(colorScheme == .dark ? 0.88 : 1)
                }
            }
            .task(id: "\(colis.id.uuidString)-\(colorScheme == .dark ? "dark" : "light")-\(Int(geo.size.width))-\(positionLivreur?.latitude ?? 0)-\(positionLivreur?.longitude ?? 0)") {
                let largeur = max(geo.size.width, 390)
                let haut = max(geo.size.height, hauteur)
                let opts = MKMapSnapshotter.Options()
                opts.region = region
                opts.size = CGSize(width: largeur, height: haut)
                opts.scale = 2.0
                opts.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat)
                opts.traitCollection = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
                let snapshotter = MKMapSnapshotter(options: opts)
                if let snap = try? await snapshotter.start() {
                    let estSombre = (colorScheme == .dark)
                    imageRendue = dessinerAnnotations(sur: snap, estSombre: estSombre)
                }
            }
        }
    }

    private func dessinerAnnotations(sur snapshot: MKMapSnapshotter.Snapshot, estSombre: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = snapshot.image.scale
        let renderer = UIGraphicsImageRenderer(size: snapshot.image.size, format: format)
        let encre: UIColor = estSombre ? UIColor(white: 0.96, alpha: 1) : UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1)
        let inverse: UIColor = estSombre ? UIColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1) : .white
        let emeraude = UIColor(red: 0.09, green: 0.62, blue: 0.42, alpha: 1)
        let carmin = UIColor(red: 0.78, green: 0.18, blue: 0.22, alpha: 1)

        return renderer.image { ctx in
            snapshot.image.draw(at: .zero)
            let cg = ctx.cgContext
            let route = KargoHeroRouteGeometry.pointsParcours(pour: colis)
            if route.count >= 2 {
                let points = route.map { snapshot.point(for: $0) }
                cg.saveGState()
                cg.setStrokeColor((colis.statut == .exception ? carmin : encre).withAlphaComponent(0.82).cgColor)
                cg.setLineWidth(2.8)
                cg.setLineCap(.round)
                cg.setLineJoin(.round)
                cg.setLineDash(phase: 0, lengths: [6, 5])
                cg.move(to: points[0])
                for pt in points.dropFirst() { cg.addLine(to: pt) }
                cg.strokePath()
                cg.restoreGState()

            }

            let relaisVisible: CLLocationCoordinate2D? = {
                guard colis.statutEffectif == .outForDelivery
                        || colis.statutEffectif == .readyForPickup
                        || colis.aUnCodeRetrait,
                      let relais = colis.coordonneePointRelais,
                      (-90.0...90.0).contains(relais.latitude),
                      (-180.0...180.0).contains(relais.longitude),
                      !(abs(relais.latitude) < 0.0001 && abs(relais.longitude) < 0.0001) else { return nil }
                return relais
            }()
            if let coord = colis.coordonneeActuelle {
                let estAuRelais = relaisVisible.map {
                    CLLocation(latitude: coord.latitude, longitude: coord.longitude)
                        .distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) <= 30
                } ?? false
                if !estAuRelais {
                    let pt = snapshot.point(for: coord)
                    let halo = CGRect(x: pt.x - 27, y: pt.y - 27, width: 54, height: 54)
                    cg.setFillColor(encre.withAlphaComponent(0.16).cgColor)
                    cg.fillEllipse(in: halo)

                    let pin = CGRect(x: pt.x - 16, y: pt.y - 16, width: 32, height: 32)
                    cg.setFillColor(encre.cgColor)
                    cg.fillEllipse(in: pin)
                    cg.setStrokeColor(inverse.cgColor)
                    cg.setLineWidth(2.4)
                    cg.strokeEllipse(in: pin)

                    let cfg = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
                    if let sym = UIImage(systemName: colis.transporteur.symbole, withConfiguration: cfg)?.withTintColor(inverse, renderingMode: .alwaysOriginal) {
                        let s = sym.size
                        sym.draw(in: CGRect(x: pt.x - s.width / 2, y: pt.y - s.height / 2, width: s.width, height: s.height))
                    }
                }
            }

            if let livreur = positionLivreur {
                let pt = snapshot.point(for: livreur)
                let marqueur = CGRect(x: pt.x - 16, y: pt.y - 16, width: 32, height: 32)
                cg.setFillColor(emeraude.cgColor)
                cg.fillEllipse(in: marqueur)
                cg.setStrokeColor(UIColor.white.withAlphaComponent(0.96).cgColor)
                cg.setLineWidth(2.4)
                cg.strokeEllipse(in: marqueur)
                let config = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
                if let symbole = UIImage(systemName: "box.truck.fill", withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                    let taille = symbole.size
                    symbole.draw(in: CGRect(
                        x: pt.x - taille.width / 2,
                        y: pt.y - taille.height / 2,
                        width: taille.width,
                        height: taille.height
                    ))
                }
            }

            if let relais = relaisVisible {
                let pt = snapshot.point(for: relais)
                let marqueur = CGRect(x: pt.x - 16, y: pt.y - 16, width: 32, height: 32)
                cg.setFillColor(UIColor.systemBlue.cgColor)
                cg.fillEllipse(in: marqueur)
                cg.setStrokeColor(UIColor.white.withAlphaComponent(0.96).cgColor)
                cg.setLineWidth(2.4)
                cg.strokeEllipse(in: marqueur)
                let config = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
                if let symbole = UIImage(systemName: "mappin.and.ellipse", withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                    let taille = symbole.size
                    symbole.draw(in: CGRect(
                        x: pt.x - taille.width / 2,
                        y: pt.y - taille.height / 2,
                        width: taille.width,
                        height: taille.height
                    ))
                }
            }

        }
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
