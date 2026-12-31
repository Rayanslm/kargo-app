import SwiftUI
import MapKit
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
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(KargoReglagesPartages.masquerPinVerrouilleKey) private var masquerPinVerrouille = true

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
        if verticalSizeClass == .compact { return 360 }
        if dynamicTypeSize.isAccessibilitySize { return 590 }
        return sizeClass == .regular ? 470 : 525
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

    private func ouvrirColis(_ id: UUID, estSplit: Bool) {
        KargoHaptics.selection()
        if estSplit {
            splitSelectionId = id
        } else {
            navigationId = id
        }
    }

    // MARK: - Contenu principal plein écran façon Apple TV

    private func contenuListe(estSplit: Bool) -> some View {
        ZStack(alignment: .top) {
            KargoGlassBackground()

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // Réserver la hauteur de la barre flottante + zone de statut.
                    // Sans cet inset, le premier colis passe derrière l'en-tête.
                    if !rechercheActive {
                        heroCarteAppleTV(estSplit: estSplit)
                            .zIndex(0)
                    } else {
                        barreRechercheOuverte
                            .padding(.top, 10)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 10)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        if !rechercheActive && !store.colisActifs.isEmpty {
                            PredictionAccueilBanner(colisSelectionne: colisHero.first(where: { $0.id == heroSelectedId }) ?? colisHero.first)
                                .padding(.bottom, 2)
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

                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 12) {
                                    ForEach(Array(liste.enumerated()), id: \.element.id) { index, item in
                                        Button {
                                            withAnimation(animKargo) {
                                                heroSelectedId = item.id
                                            }
                                            ouvrirColis(item.id, estSplit: estSplit)
                                        } label: {
                                            carteColis(item, estSelectionne: heroSelectedId == item.id)
                                                .frame(width: sizeClass == .compact ? 238 : 280)
                                                .frame(maxHeight: .infinity, alignment: .top)
                                        }
                                        .buttonStyle(CartePressionStyle())
                                        .accessibilityIdentifier("home-parcel-card-\(index)")
                                    }
                                }
                                .padding(.horizontal, 2)
                                .padding(.vertical, 4)
                            }
                            .scrollClipDisabled()
                            .accessibilityIdentifier("home-parcel-carousel")

                            ForEach(liste) { item in
                                ligneColis(item, estSplit: estSplit)
                            }
                        }

                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 150)

                    // Donne assez de course au ScrollView pour valider la rétraction du bandeau en UI-test.
                    // Cette zone est absente de toute exécution normale de l'application.
                    if KargoRuntime.estModeUITest {
                        Color.clear
                            .frame(height: 600)
                            .accessibilityHidden(true)
                    }
                }
                // La grande carte monte jusqu'en haut ; les autres contenus passent sous l'en-tête.
                .padding(.top, rechercheActive ? 124 : 106)
            }
            .ignoresSafeArea(edges: .top)
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                min(max((geo.contentOffset.y + geo.contentInsets.top) / 190, 0), 1)
            } action: { _, progression in
                progressionDefilementHero = progression
                // La progression suit directement le geste : pas d'animation retardée pendant le scroll.
            }
            .kargoMargeBasTabBar()
            .refreshable {
                KargoHaptics.impact(.light)
                await store.rafraichirTout()
                await store.synchroniserGmailSilencieusementSiConnecte(forcer: true)
            }

            // Barre supérieure flottante façon Apple TV (transparente sur le Hero)
            barreSuperieureFlottante
                .zIndex(3)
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
                Text("Accueil")
                    .font(.system(size: sizeClass == .compact ? 27 : 31, weight: .bold, design: .default))
                    .foregroundStyle(KargoPalette.encre)
                    .tracking(-0.75)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(0)
                    .accessibilityIdentifier("home-header-title")
                    // Masquer directement le nœud du titre : le conteneur HStack
                    // peut rester présent dans l'arbre d'accessibilité SwiftUI.
                    .accessibilityHidden(!KargoScrollChrome.estAccessible(progression))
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

            GlassEffectContainer(spacing: sizeClass == .compact ? 4 : 8) {
                HStack(spacing: sizeClass == .compact ? 4 : 8) {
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
                        .frame(width: 38, height: 38)
                        .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .background(KargoPalette.surfaceCalme.opacity(0.94), in: Circle())
                    .overlay(Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75))
                    .shadow(color: Color.black.opacity(0.045), radius: 5, y: 2)
                    .disabled(store.enSyncGmail)
                    .accessibilityLabel("Synchroniser Gmail")
                }

                NavigationLink {
                    StatsView()
                } label: {
                    Image(systemName: "chart.bar")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(KargoPalette.encre)
                        .frame(width: 38, height: 38)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .background(KargoPalette.surfaceCalme.opacity(0.94), in: Circle())
                    .overlay(Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75))
                    .shadow(color: Color.black.opacity(0.045), radius: 5, y: 2)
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
                        .frame(width: 38, height: 38)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .background(KargoPalette.surfaceCalme.opacity(0.94), in: Circle())
                    .overlay(Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75))
                    .shadow(color: Color.black.opacity(0.045), radius: 5, y: 2)
                .accessibilityLabel(afficherRecherche ? "Fermer la recherche" : "Rechercher")

                Button {
                    KargoHaptics.impact(.light)
                    numeroPreRempliAjout = ""
                    afficherAjout = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(KargoPalette.encre)
                        .frame(width: 38, height: 38)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                    .background(KargoPalette.surfaceCalme.opacity(0.94), in: Circle())
                    .overlay(Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75))
                    .shadow(color: Color.black.opacity(0.045), radius: 5, y: 2)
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
        .padding(.top, sizeClass == .compact ? 4 : 6)
        .padding(.bottom, sizeClass == .compact ? 6 : 8)
        .background(alignment: .top) {
            LinearGradient(colors: [KargoPalette.fond.opacity(0.94), KargoPalette.fond.opacity(0.72), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 116).allowsHitTesting(false)
        }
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
                                    KargoHeroMapPage(
                                        colis: c,
                                        index: idx,
                                        total: total,
                                        hauteur: hauteurHero,
                                        estSelectionnee: estPageActive,
                                        onOuvrir: { ouvrirColis(c.id, estSplit: estSplit) },
                                        onGuichet: {
                                            KargoHaptics.impact(.light)
                                            colisGuichet = c
                                        },
                                        onCopier: {
                                            UIPasteboard.general.string = c.numeroSuivi
                                            KargoHaptics.success()
                                            store.afficherBandeau("Numéro copié !")
                                        }
                                    )
                                    .frame(width: viewport.size.width, height: hauteurHero)
                                    .id(c.id)
                                    .accessibilityIdentifier("hero-card-\(idx)")
                                }
                            }
                            .scrollTargetLayout()
                        }
                        .scrollIndicators(.hidden)
                        .scrollTargetBehavior(.paging)
                        .scrollPosition(id: $heroSelectedId)
                        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                        .frame(width: viewport.size.width, height: hauteurHero)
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
                            .padding(.bottom, 12)
                        }
                    }
                    .frame(width: viewport.size.width, height: hauteurHero)
                    .clipped()
                }
                // Le viewport du hero reste une fenêtre fixe : aucun CTA ni compteur
                // ne peut dépasser latéralement ou se détacher du carrousel au scroll.
                .frame(maxWidth: .infinity)
                .frame(height: hauteurHero)
                .clipped()
            }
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
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(KargoPalette.surfaceSubtile)
                    .frame(width: 60, height: 60)
                Image(systemName: "shippingbox")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(KargoPalette.encre)
            }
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
                    Text("Ajouter un colis")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KargoPalette.encreInverse)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(KargoPalette.encre, in: .capsule)
            }
            .buttonStyle(.plain)
            .listItemTint(KargoPalette.encreInverse)
            .accessibilityIdentifier("bouton-ajouter-vide")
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
                .opacity(reduceMotion || phase.isIdentity ? 1 : 0.72)
                .scaleEffect(reduceMotion || phase.isIdentity ? 1 : 0.965)
                .blur(radius: reduceMotion || phase.isIdentity ? 0 : 1.4)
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
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 12) {
                KargoCarrierMonogram(
                    transporteur: c.transporteur,
                    taille: 42,
                    estLive: c.statutEffectif == .outForDelivery
                )

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(c.nom)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                            .minimumScaleFactor(0.88)
                            .layoutPriority(1)

                        Spacer(minLength: 4)

                        StatutBadge(statut: c.statutEffectif, compact: true)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: c.estEnPointRelais ? "mappin.circle.fill" : "location.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                        Text(c.lieuExactAffiche.isEmpty ? c.marchand : c.lieuExactAffiche)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)
                        if liveManager.estEpingle(c) {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if c.estRetour {
                            Text("Retour")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(KargoPalette.surfaceSubtile, in: .capsule)
                                .fixedSize(horizontal: true, vertical: false)
                        } else if c.estDansFenetreRetractation, let jours = c.joursRestantsRetractation, jours < 3 {
                            let couleurRetract: Color = jours <= 1 ? KargoPalette.carmin : KargoPalette.ambre
                            Text(jours == 0 ? "Dernier j." : "Rétract. \(jours)j")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(couleurRetract)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(couleurRetract.opacity(0.14), in: .capsule)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }

            KargoMiniRail(progression: c.progression, couleur: c.statutEffectif.couleur)
                .animation(animKargo, value: c.progression)

            HStack(spacing: 8) {
                Text(c.transporteur.nom)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    if c.photoTransporteur?.aContenu == true {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(KargoPalette.surfaceSubtile, in: .capsule)
                            .accessibilityLabel("Photo de livraison disponible")
                    }

                    if c.statutEffectif == .outForDelivery, let drv = c.suiviLivreur, drv.aInfosUtiles {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(KargoPalette.emeraude)
                                .frame(width: 5.5, height: 5.5)
                            Text(drv.arretsRestants.map { "\($0) arr." } ?? (drv.creneau ?? "Live"))
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(KargoPalette.surfaceSubtile, in: .capsule)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    } else if c.statutEffectif == .outForDelivery, c.urlSuiviLivreurOfficiel != nil {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(KargoPalette.emeraude)
                                .frame(width: 5.5, height: 5.5)
                            Text("Live")
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(KargoPalette.surfaceSubtile, in: .capsule)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    if let pin = c.codeRetrait, !pin.isEmpty, !masquerPinVerrouille {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.open.fill")
                            Text(pin)
                        }
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(KargoPalette.surfaceSubtile, in: .capsule)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    if c.estDisponibleRetrait {
                        Label("À retirer", systemImage: "shippingbox.and.arrow.down.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(c.statutEffectif.couleur)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    } else if let eta = c.compteAReboursETA {
                        Text(eta)
                            .contentTransition(.numericText())
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(c.statutEffectif == .exception ? KargoPalette.carmin : KargoPalette.encre)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
        .padding(15)
        .kargoContentCard(cornerRadius: KargoRayon.secondaire)
        .overlay(alignment: .leading) {
            Capsule()
                .fill(c.statutEffectif.couleur.opacity(0.88))
                .frame(width: 3)
                .padding(.vertical, 16)
                .padding(.leading, 1)
        }
        .overlay(
            RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous)
                .stroke(estSelectionne ? KargoPalette.cyan.opacity(0.75) : KargoPalette.bordureSubtile, lineWidth: estSelectionne ? 1.5 : 0.7)
        )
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
                    .foregroundStyle(couleurPastille)
                Text("\(store.colisActifs.count) en cours")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentTransition(.numericText(value: Double(store.colisActifs.count)))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .kargoGlassCapsule(interactive: false)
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
        aPositionReelle: Bool,
        nombrePoints: Int
    ) -> Bool {
        estSelectionnee && sceneActive && !reduceMotion && !estUITest
            && (aPositionReelle || nombrePoints >= 1)
    }

    static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge1 > edge0 else { return x >= edge1 ? 1.0 : 0.0 }
        let t = min(max((x - edge0) / (edge1 - edge0), 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    /// Segment local réellement visible dans le cadrage du Hero.
    /// Évite d'animer le marqueur depuis un ancien hub à l'autre bout du monde
    /// alors que la caméra reste centrée sur la dernière position connue.
    static func pointsParcours(pour colis: Colis) -> [CLLocationCoordinate2D] {
        var points = colis.itineraire
        let gpsRecent: CLLocationCoordinate2D? = {
            guard let coord = colis.suiviLivreur?.coordonnee,
                  let date = colis.suiviLivreur?.dernierePositionDate else { return nil }
            let age = Date().timeIntervalSince(date)
            return age >= 0 && age <= 20 * 60 ? coord : nil
        }()
        let positionCourante = gpsRecent ?? colis.coordonneeActuelle

        if let positionCourante {
            let centre = CLLocation(latitude: positionCourante.latitude, longitude: positionCourante.longitude)
            let indicesLocaux = points.indices.filter { index in
                let point = points[index]
                return centre.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude)) <= 350_000
            }
            if let premierIndexLocal = indicesLocaux.first {
                points = Array(points[premierIndexLocal...])
            } else {
                points = []
            }

            if let dernier = points.last {
                let distance = CLLocation(latitude: dernier.latitude, longitude: dernier.longitude)
                    .distance(from: centre)
                if distance > 120 { points.append(positionCourante) }
            } else {
                points = [positionCourante]
            }
        }

        return points
    }

    /// Génère une courbe douce (légèrement arquée sur les longs trajets) reliant toutes les étapes traversées.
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
            let dLat = b.latitude - a.latitude
            let dLon = b.longitude - a.longitude
            let dist = hypot(dLat, dLon)

            // Courbure aérienne subtile sur les trajets régionaux/internationaux (> 0,4°),
            // quasiment linéaire sur les trajets urbains courts pour rester fidèle aux rues.
            let facteurArc: Double = dist > 0.4 ? min(0.14, 0.05 + dist * 0.0012) : 0.0
            let perpLat = dist > 0.0001 ? abs(dLon) / dist : 0.0
            let midLat = (a.latitude + b.latitude) * 0.5 + dist * facteurArc * max(0.35, perpLat)
            let midLon = (a.longitude + b.longitude) * 0.5
            let ctrl = CLLocationCoordinate2D(
                latitude: min(max(midLat, -82.0), 82.0),
                longitude: midLon
            )

            let startIdx = (i == 0) ? 0 : 1
            for s in startIdx...steps {
                let t = Double(s) / Double(steps)
                let inv = 1.0 - t
                let lat = inv * inv * a.latitude + 2.0 * inv * t * ctrl.latitude + t * t * b.latitude
                let lon = inv * inv * a.longitude + 2.0 * inv * t * ctrl.longitude + t * t * b.longitude
                resultat.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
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

private struct KargoHeroMapPage: View {
    let colis: Colis
    let index: Int
    let total: Int
    let hauteur: CGFloat
    let estSelectionnee: Bool
    let onOuvrir: () -> Void
    let onGuichet: () -> Void
    let onCopier: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var debutCycle: Date = Date()
    @State private var progressionDepartHero: Double = 0
    @State private var progressionCibleHero: Double = 0
    @State private var debutInterpolationProgressionHero: Date = Date()
    @State private var geometrieCachee: GeometrieParcoursHero?
    @State private var positionCarteHero: MapCameraPosition = .automatic

    private struct GeometrieParcoursHero {
        let signature: String
        let points: [CLLocationCoordinate2D]
        let courbe: [CLLocationCoordinate2D]
        let cum: [Double]
    }

    private var signatureGeometrie: String {
        "\(colis.id.uuidString)-\(colis.etapes.count)-\(colis.latitude ?? 0)-\(colis.longitude ?? 0)-\(colis.pickupLat ?? 0)-\(colis.pickupLon ?? 0)-\(colis.suiviLivreur?.latitude ?? 0)-\(colis.suiviLivreur?.longitude ?? 0)"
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
        // Une seule position confirmée suffit : le colis pulse sur place tant qu'un trajet complet n'existe pas.
        KargoHeroRouteGeometry.animationAutorisee(
            estSelectionnee: estSelectionnee,
            sceneActive: scenePhase == .active,
            reduceMotion: reduceMotion,
            estUITest: KargoRuntime.estModeUITest,
            aPositionReelle: aPositionReelle,
            nombrePoints: pointsParcours.count
        )
    }

    private var coordonneeAnimation: CLLocationCoordinate2D? {
        colis.coordonneeActuelle ?? colis.suiviLivreur?.coordonnee ?? pointsParcours.last
    }

    private var regionCarteHero: MKCoordinateRegion {
        // Cadrer la zone récente autour du colis, plutôt que l’itinéraire international complet.
        let gpsRecent: CLLocationCoordinate2D? = {
            guard let coord = colis.suiviLivreur?.coordonnee,
                  let date = colis.suiviLivreur?.dernierePositionDate,
                  Date().timeIntervalSince(date) >= 0,
                  Date().timeIntervalSince(date) <= 20 * 60 else { return nil }
            return coord
        }()
        let dernierScan = colis.etapes.sorted { $0.date > $1.date }.first(where: { $0.coordonnee != nil })?.coordonnee
        let centre = gpsRecent ?? colis.coordonneeActuelle ?? dernierScan
        if let centre {
            let focus = CLLocation(latitude: centre.latitude, longitude: centre.longitude)
            let pointsProches = (pointsParcours + [centre]).filter { point in
                CLLocation(latitude: point.latitude, longitude: point.longitude).distance(from: focus) <= 350_000
            }
            if pointsProches.count >= 2 {
                let lats = pointsProches.map(\.latitude)
                let lons = pointsProches.map(\.longitude)
                if let minLat = lats.min(), let maxLat = lats.max(), let minLon = lons.min(), let maxLon = lons.max() {
                    let latDelta = min(max(max(abs(maxLat - centre.latitude), abs(centre.latitude - minLat)) * 2.35, 0.22), 4.5)
                    let lonDelta = min(max(max(abs(maxLon - centre.longitude), abs(centre.longitude - minLon)) * 2.35, 0.22), 5.5)
                    return MKCoordinateRegion(center: centre, span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta))
                }
            }
            return MKCoordinateRegion(center: centre, span: MKCoordinateSpan(latitudeDelta: 1.15, longitudeDelta: 1.44))
        }
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 46.2, longitude: 2.4), span: MKCoordinateSpan(latitudeDelta: 9.0, longitudeDelta: 9.0))
    }

    private var aPositionReelle: Bool {
        colis.coordonneeActuelle != nil || colis.suiviLivreur?.coordonnee != nil
    }

    private func progressionHeroAffichee(aLaDate date: Date) -> Double {
        let duree = reduceMotion ? 0.01 : 1.2
        let t = min(max(date.timeIntervalSince(debutInterpolationProgressionHero) / duree, 0), 1)
        let courbe = t * t * (3 - 2 * t)
        return progressionDepartHero + (progressionCibleHero - progressionDepartHero) * courbe
    }

    private func initialiserProgressionHero() {
        let valeur = colis.progressionNormalisee
        progressionDepartHero = valeur
        progressionCibleHero = valeur
        debutInterpolationProgressionHero = Date()
    }

    private func actualiserProgressionHero(_ valeurBrute: Double) {
        let maintenant = Date()
        progressionDepartHero = progressionHeroAffichee(aLaDate: maintenant)
        progressionCibleHero = valeurBrute.isFinite ? min(max(valeurBrute, 0), 1) : 0
        debutInterpolationProgressionHero = maintenant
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

    private var ligneMetadonnees: String {
        var parts: [String] = [colis.transporteur.nom]
        if !colis.marchand.isEmpty && colis.marchand.lowercased() != colis.transporteur.nom.lowercased() {
            parts.append(colis.marchand)
        }
        if let creneau = colis.suiviLivreur?.creneau, !creneau.isEmpty {
            parts.append(creneau)
        } else if let eta = colis.compteAReboursETA {
            parts.append(eta)
        } else {
            parts.append("\(Int((colis.progression * 100).rounded())) %")
        }
        return parts.joined(separator: " · ")
    }

    private var couleurTrajetHero: Color {
        colis.statut == .exception ? KargoPalette.carmin : KargoPalette.couleurTransporteur(colis.transporteurId, fallback: colis.transporteur.couleur)
    }

    @ViewBuilder
    private func carteLiveHero(geom: GeometrieParcoursHero) -> some View {
        let route = geom.points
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
                                couleurTrace.opacity(colorScheme == .dark ? 0.42 : 0.32),
                                style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round)
                            )
                    }

                    if let coord = colis.coordonneeActuelle, !(animerParcours && courbe.count >= 2) {
                        let estRelais = colis.coordonneePointRelais != nil && (colis.statut == .outForDelivery || colis.aUnCodeRetrait)
                        Annotation("", coordinate: coord, anchor: .center) {
                            KargoParcelMapMarker(
                                symbol: courbe.count < 2 ? colis.symboleVehiculeCarte : (estRelais ? "lock.open.fill" : colis.symboleVehiculeCarte),
                                accent: .white,
                                selected: true,
                                size: 36,
                                mode: estRelais ? nil : colis.modeTransportCarte
                            )
                        }
                    }

                    if let drvCoord = colis.suiviLivreur?.coordonnee,
                       !animerParcours {
                        Annotation("", coordinate: drvCoord, anchor: .center) {
                            KargoParcelMapMarker(
                                symbol: "box.truck.fill",
                                accent: KargoPalette.emeraude,
                                selected: false,
                                size: 34,
                                mode: .camion
                            )
                        }
                    }
                }
                .mapStyle(.standard(elevation: .flat, emphasis: .muted))
                .ignoresSafeArea()
                .allowsHitTesting(false)

                TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !animerParcours)) { context in
                    let elapsed = max(0, context.date.timeIntervalSince(debutCycle))
                    let etat = animerParcours
                        ? KargoHeroRouteGeometry.etatAnimationFondue(temps: elapsed, dureeCycle: 18.0)
                        : KargoHeroAnimationState(progression: 1.0, opaciteGlobale: 1.0, pulseArrivee: 0.0, phaseHaloSeul: 0.0)
                    // La tête du colis suit le cycle temporel animé ; la progression métier
                    // reste réservée à la barre de progression de livraison.
                    let t = animerParcours ? etat.progression : progressionHeroAffichee(aLaDate: context.date)
                    let fondu = animerParcours ? etat.opaciteGlobale : 1.0
                    let pulse = animerParcours
                        ? (courbe.count >= 2 ? etat.pulseArrivee : 0.5 + 0.5 * sin(etat.phaseHaloSeul * 2.0 * .pi))
                        : 0.0
                    let afficherTrainee = courbe.count >= 2 && fondu > 0.01 && t > 0.01
                    let sFond = afficherTrainee ? KargoHeroRouteGeometry.tranche(courbe: courbe, longueursCumulees: geom.cum, de: 0.0, a: t) : []
                    let sQueueLarge = afficherTrainee ? KargoHeroRouteGeometry.tranche(courbe: courbe, longueursCumulees: geom.cum, de: max(0.0, t - 0.44), a: t) : []
                    let sQueueDouce = afficherTrainee ? KargoHeroRouteGeometry.tranche(courbe: courbe, longueursCumulees: geom.cum, de: max(0.0, t - 0.24), a: t) : []
                    let sHaloTete = afficherTrainee ? KargoHeroRouteGeometry.tranche(courbe: courbe, longueursCumulees: geom.cum, de: max(0.0, t - 0.16), a: t) : []
                    let sCoeurTete = afficherTrainee ? KargoHeroRouteGeometry.tranche(courbe: courbe, longueursCumulees: geom.cum, de: max(0.0, t - 0.09), a: t) : []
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
                            func dessiner(_ points: [CLLocationCoordinate2D], couleur: Color, largeur: CGFloat) {
                                guard points.count >= 2 else { return }
                                var path = Path()
                                var commence = false
                                for coord in points {
                                    guard let point = proxy.convert(coord, to: .local) else { continue }
                                    if !commence {
                                        path.move(to: point)
                                        commence = true
                                    } else {
                                        path.addLine(to: point)
                                    }
                                }
                                context.stroke(path, with: .color(couleur), style: StrokeStyle(lineWidth: largeur, lineCap: .round, lineJoin: .round))
                            }
                            dessiner(sFond, couleur: couleurTrace.opacity(0.24 * fondu), largeur: 2.6)
                            dessiner(sQueueLarge, couleur: couleurTrace.opacity(0.38 * fondu), largeur: 3.2)
                            dessiner(sQueueDouce, couleur: couleurTrace.opacity(0.62 * fondu), largeur: 3.8)
                            dessiner(sHaloTete, couleur: couleurTrace.opacity(0.17 * fondu), largeur: 9.5)
                            dessiner(sCoeurTete, couleur: couleurTrace.opacity(0.94 * fondu), largeur: 3.4)

                            // Deux chevrons glissent sur la polyline derrière le colis.
                            if animerParcours && courbe.count >= 2 {
                                for recul in [0.055, 0.115] {
                                    let tChevron = max(0, t - recul)
                                    if let coord = KargoHeroRouteGeometry.point(sur: courbe, longueursCumulees: geom.cum, a: tChevron),
                                       let avant = proxy.convert(coord, to: .local),
                                       let suivantCoord = KargoHeroRouteGeometry.point(sur: courbe, longueursCumulees: geom.cum, a: min(1, tChevron + 0.012)),
                                       let suivant = proxy.convert(suivantCoord, to: .local) {
                                        let dx = suivant.x - avant.x
                                        let dy = suivant.y - avant.y
                                        let longueur = max(1, hypot(dx, dy))
                                        let ux = dx / longueur
                                        let uy = dy / longueur
                                        let px = -uy
                                        let py = ux
                                        let pointe = CGPoint(x: avant.x + ux * 5, y: avant.y + uy * 5)
                                        let base = CGPoint(x: avant.x - ux * 4, y: avant.y - uy * 4)
                                        var chevron = Path()
                                        chevron.move(to: CGPoint(x: base.x + px * 4, y: base.y + py * 4))
                                        chevron.addLine(to: pointe)
                                        chevron.addLine(to: CGPoint(x: base.x - px * 4, y: base.y - py * 4))
                                        context.stroke(chevron, with: .color(.white.opacity(0.72 * fondu)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                                    }
                                }
                            }
                        }
                        .allowsHitTesting(false)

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
            if aPositionReelle || !pointsParcours.isEmpty {
                if KargoRuntime.estModeUITest {
                    KargoHeroMapSnapshotView(
                        colis: colis,
                        region: regionCarteHero,
                        hauteur: hauteur
                    )
                    .allowsHitTesting(false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let geom = geometrieActive
                    carteLiveHero(geom: geom)
                    .onAppear {
                        initialiserProgressionHero()
                        if geometrieCachee?.signature != signatureGeometrie {
                            geometrieCachee = construireGeometrie()
                        }
                        if estSelectionnee {
                            debutCycle = Date()
                            positionCarteHero = .region(regionCarteHero)
                        }
                    }
                    .onChange(of: signatureGeometrie) { _, _ in
                        geometrieCachee = construireGeometrie()
                        if estSelectionnee {
                            debutCycle = Date()
                            withAnimation(KargoAnim.camera(reduceMotion)) {
                                positionCarteHero = .region(regionCarteHero)
                            }
                        }
                    }
                    .onChange(of: estSelectionnee) { _, selectionnee in
                        if selectionnee {
                            initialiserProgressionHero()
                            debutCycle = Date()
                            withAnimation(KargoAnim.camera(reduceMotion)) {
                                positionCarteHero = .region(regionCarteHero)
                            }
                        }
                    }
                    .onChange(of: colis.progression) { _, nouvelleProgression in
                        actualiserProgressionHero(nouvelleProgression)
                    }
                    .onChange(of: scenePhase) { _, phase in
                        if phase == .active && estSelectionnee {
                            debutCycle = Date()
                            actualiserProgressionHero(colis.progression)
                        }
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
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: scenePhase != .active || reduceMotion || KargoRuntime.estModeUITest)) { context in
                        Group {
                            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.8) / 3.8
                            let angle = phase * 2.0 * .pi
                            ZStack {
                            Circle()
                                .stroke(couleurTrajetHero.opacity(0.20), style: StrokeStyle(lineWidth: 1.2, dash: [4, 7]))
                                .frame(width: 154, height: 154)
                            Circle()
                                .fill(couleurTrajetHero.opacity(0.09))
                                .frame(width: 94, height: 94)
                                .scaleEffect(reduceMotion ? 1 : 0.94 + 0.06 * sin(angle))
                            KargoCarrierMonogram(transporteur: colis.transporteur, couleurAccent: couleurTrajetHero, taille: 64, estLive: colis.statut == .outForDelivery)
                            Image(systemName: "shippingbox.fill")
                                .font(.system(size: 25, weight: .bold))
                                .foregroundStyle(couleurTrajetHero)
                                .padding(9)
                                .background(KargoPalette.surfaceCalme, in: Circle())
                                .overlay(Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.8))
                                .shadow(color: couleurTrajetHero.opacity(0.24), radius: 9, y: 3)
                                .rotationEffect(.degrees(reduceMotion ? 0 : sin(angle) * 12))
                                .offset(
                                    x: reduceMotion ? 76 : cos(angle) * 76,
                                    y: reduceMotion ? 0 : sin(angle) * 34
                                )
                            }
                            .frame(width: 190, height: 190)
                        }
                    }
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
            .accessibilityLabel("Ouvrir la section Carte centrée sur \(colis.nom)")
            .frame(maxHeight: .infinity, alignment: .top)
            // 2. Voile supérieur subtil pour que l'heure 9:41 et « Kargo » restent ultra-lisibles
            VStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.035, green: 0.055, blue: 0.09).opacity(0.98),
                        Color(red: 0.035, green: 0.055, blue: 0.09).opacity(0.82),
                        Color(red: 0.035, green: 0.055, blue: 0.09).opacity(0.36),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 230)
                Spacer()
            }
            .allowsHitTesting(false)

            LinearGradient(stops: [
                .init(color: .clear, location: 0.28),
                .init(color: Color(red: 0.015, green: 0.025, blue: 0.055).opacity(0.30), location: 0.56),
                .init(color: Color(red: 0.015, green: 0.025, blue: 0.055).opacity(0.78), location: 1.0)
            ], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            // 4. Bandeau overlay centré façon Apple TV
            VStack(spacing: 10) {
                // Scrim local : contraste constant des textes/CTA sans assombrir la Map entière.
                // Eyebrow statut + lieu + compteur discret
                HStack(spacing: 6) {
                    Image(systemName: colis.statut.symbole)
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
                    Text(ligneEyebrow).font(.caption2.weight(.semibold)).tracking(0.8)
                        .foregroundStyle(.white.opacity(0.94)).lineLimit(1)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.white.opacity(0.10), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.7))

                // Nom du colis (titre fort centré)
                Button(action: onOuvrir) {
                    VStack(spacing: 5) {
                        Text(colis.nom)
                            .font(.system(.title2, design: .default, weight: .bold))
                            .tracking(-0.3)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(ligneMetadonnees)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.white.opacity(0.86))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, 22)
                }
                .buttonStyle(.plain)

                // Piste de progression hairline monochrome centrée
                KargoMiniRail(progression: colis.progression, couleur: colis.statut.couleur)
                    .frame(maxWidth: 164)
                    .padding(.top, 1)

                // Rangée CTA façon Apple TV : pilule monochrome contrastée + boutons circulaires givrés
                HStack(spacing: 10) {
                    Button(action: onOuvrir) {
                        HStack(spacing: 7) {
                            Image(systemName: "shippingbox.fill")
                                .font(.caption.weight(.bold))
                            Text("Ouvrir")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(Color(red: 0.05, green: 0.08, blue: 0.13))
                        .padding(.horizontal, 26)
                        .frame(height: 44)
                        .background(.white, in: .capsule)
                    }
                    .buttonStyle(CartePressionStyle())
                    .accessibilityLabel("Ouvrir \(colis.nom)")

                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                    if colis.aUnCodeRetrait || colis.estEnPointRelais {
                        Button(action: onGuichet) {
                            Image(systemName: "qrcode")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(couleurTrajetHero)
                                .frame(width: 44, height: 44)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .background(KargoPalette.surfaceCalme.opacity(0.94), in: Circle())
                    .overlay(Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75))
                    .shadow(color: Color.black.opacity(0.045), radius: 5, y: 2)
                        .accessibilityLabel("Présenter au guichet")
                    } else if colis.photoTransporteur?.aContenu == true {
                        Button(action: onOuvrir) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(couleurTrajetHero)
                                .frame(width: 44, height: 44)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .background(KargoPalette.surfaceCalme.opacity(0.94), in: Circle())
                    .overlay(Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75))
                    .shadow(color: Color.black.opacity(0.045), radius: 5, y: 2)
                        .accessibilityLabel("Voir la photo du transporteur")
                    }

                    Button(action: onCopier) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(couleurTrajetHero)
                            .frame(width: 44, height: 44)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .background(KargoPalette.surfaceCalme.opacity(0.94), in: Circle())
                    .overlay(Circle().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75))
                    .shadow(color: Color.black.opacity(0.045), radius: 5, y: 2)
                    .accessibilityLabel("Copier le numéro de suivi")
                        }
                    }
                }
                .padding(.top, 4)
            }
            .padding(.bottom, total > 1 ? 36 : 18)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .background(alignment: .bottom) {
                KargoPalette.heroBottomFade(colorScheme)
                    .frame(height: 360)
                .allowsHitTesting(false)
            }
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
                }
            }
            .task(id: "\(colis.id.uuidString)-\(colorScheme == .dark ? "dark" : "light")-\(Int(geo.size.width))") {
                let largeur = max(geo.size.width, 390)
                let haut = max(geo.size.height, hauteur)
                let opts = MKMapSnapshotter.Options()
                opts.region = region
                opts.size = CGSize(width: largeur, height: haut)
                opts.scale = 2.0
                opts.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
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
            let route = colis.itineraire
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

                for pt in points.dropLast() {
                    let r = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
                    cg.setFillColor(encre.withAlphaComponent(0.75).cgColor)
                    cg.fillEllipse(in: r)
                    cg.setStrokeColor(inverse.cgColor)
                    cg.setLineWidth(1.5)
                    cg.strokeEllipse(in: r)
                }
            }

            if let coord = colis.coordonneeActuelle {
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

                let estRelais = colis.coordonneePointRelais != nil && (colis.statut == .outForDelivery || colis.aUnCodeRetrait)
                let symName = estRelais ? "lock.open.fill" : colis.transporteur.symbole
                let cfg = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
                if let sym = UIImage(systemName: symName, withConfiguration: cfg)?.withTintColor(inverse, renderingMode: .alwaysOriginal) {
                    let s = sym.size
                    sym.draw(in: CGRect(x: pt.x - s.width / 2, y: pt.y - s.height / 2, width: s.width, height: s.height))
                }
            }

            if let drvCoord = colis.suiviLivreur?.coordonnee {
                let pt = snapshot.point(for: drvCoord)
                let halo = CGRect(x: pt.x - 24, y: pt.y - 24, width: 48, height: 48)
                cg.setFillColor(emeraude.withAlphaComponent(0.22).cgColor)
                cg.fillEllipse(in: halo)

                let pin = CGRect(x: pt.x - 14, y: pt.y - 14, width: 28, height: 28)
                cg.setFillColor(emeraude.cgColor)
                cg.fillEllipse(in: pin)
                cg.setStrokeColor(inverse.cgColor)
                cg.setLineWidth(2.2)
                cg.strokeEllipse(in: pin)

                let cfg = UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)
                if let sym = UIImage(systemName: "box.truck.fill", withConfiguration: cfg)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                    let s = sym.size
                    sym.draw(in: CGRect(x: pt.x - s.width / 2, y: pt.y - s.height / 2, width: s.width, height: s.height))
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
