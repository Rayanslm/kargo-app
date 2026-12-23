import SwiftUI
import UIKit

private enum SousFiltrePill: String, CaseIterable, Identifiable {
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

    @State private var pill: SousFiltrePill = .enCours
    @State private var tri: TriColis = .eta
    @State private var recherche = ""
    @State private var afficherAjout = false
    @State private var colisGuichet: Colis?
    @State private var navigationId: UUID?
    /// Demande d'ouverture dont la boucle de relance tourne déjà.
    @State private var ouvertureEnRelance: UUID?
    @State private var splitSelectionId: UUID?
    @State private var liveManager = LiveActivityManager.shared
    @State private var afficherEtatServeur = false
    @State private var testServeurEnCours = false
    @State private var gmailCandidats: [GmailParcelDTO] = []
    @State private var gmailScanned = 0
    @State private var afficherApercuGmail = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pillNS

    private var animKargo: Animation? {
        reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82)
    }

    private var nbRetractationUrgents: Int {
        store.colis.filter {
            !$0.archive && $0.estDansFenetreRetractation && ($0.joursRestantsRetractation ?? 99) < 3
        }.count
    }

    private var liste: [Colis] {
        var base: [Colis]
        switch pill {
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
            guard newValue != nil else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                ouvrirDetailDemandeSiPossible()
            }
        }
        // Colis arrivé plus tard (synchro) ou fin de la vérification : retenter l'ouverture en attente.
        .onChange(of: store.colis.map(\.id)) { _, _ in
            ouvrirDetailDemandeSiPossible()
        }
        .onChange(of: store.verificationLancementTerminee) { _, _ in
            ouvrirDetailDemandeSiPossible()
        }
    }

    /// Ouvre le colis demandé (notification, lien kargo://colis/<uuid>, capture CI).
    /// S'il n'est pas encore dans le store, la demande est gardée jusqu'à la fin de la synchro de lancement,
    /// puis abandonnée si le colis reste introuvable (pas de boucle : rien n'est réécrit tant qu'on attend).
    private func ouvrirDetailDemandeSiPossible() {
        guard let id = store.colisSelectionnePourDetail else { return }
        // La fiche demandée est déjà à l'écran : rien à faire.
        if store.detailVisibleId == id {
            store.colisSelectionnePourDetail = nil
            return
        }
        let present = store.colis.contains(where: { $0.id == id })
        switch OuvertureColisDemandee.suite(present: present, synchroTerminee: store.verificationLancementTerminee) {
        case .ouvrir:
            if sizeClass == .regular {
                splitSelectionId = id
                store.colisSelectionnePourDetail = nil
            } else if ouvertureEnRelance != id {
                ouvertureEnRelance = id
                Task { @MainActor in
                    await relancerOuvertureJusquaAffichage(id)
                    if ouvertureEnRelance == id { ouvertureEnRelance = nil }
                }
            }
        case .abandonner:
            store.colisSelectionnePourDetail = nil
        case .conserver:
            break
        }
    }

    /// Pose la destination et vérifie que la fiche s'affiche vraiment (ColisDetailView.onAppear).
    /// Si la demande est toujours en attente, on redéclenche la navigation (en repassant par nil si
    /// l'id était déjà posé sans que la fiche soit apparue). La demande n'est effacée que par l'affichage.
    private func relancerOuvertureJusquaAffichage(_ id: UUID) async {
        for attente in [0, 350, 700, 1200, 2000] {
            if attente > 0 { try? await Task.sleep(for: .milliseconds(attente)) }
            guard store.colisSelectionnePourDetail == id else { return }
            if store.detailVisibleId == id {
                store.colisSelectionnePourDetail = nil
                return
            }
            guard store.colis.contains(where: { $0.id == id }) else { continue }
            if navigationId == id {
                navigationId = nil
                try? await Task.sleep(for: .milliseconds(80))
                guard store.colisSelectionnePourDetail == id else { return }
            }
            navigationId = id
        }
        // Dernière vérification après la dernière tentative.
        try? await Task.sleep(for: .milliseconds(1500))
        if store.colisSelectionnePourDetail == id, store.detailVisibleId == id {
            store.colisSelectionnePourDetail = nil
        }
    }

    private func contenuListe(estSplit: Bool) -> some View {
        ZStack {
            KargoGlassBackground()

            ScrollViewReader { scrollProxy in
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
                        withAnimation(animKargo) { pill = pill == .incidents ? .enCours : .incidents }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.title3)
                                .foregroundStyle(KargoPalette.carmin)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(store.nbIncidents) colis avec incident")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(pill == .incidents ? "Filtre actif — touche pour tout afficher" : "Touche pour vérifier les colis concernés")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: pill == .incidents ? "xmark.circle.fill" : "chevron.right")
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
                        withAnimation(animKargo) {
                            pill = .retours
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
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 16, trailing: 16))

                // Barre de filtres simple sans verre ni ombre (défilement bord à bord)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SousFiltrePill.allCases) { p in
                            let actif = pill == p
                            let urgenceRetours = p == .retours && nbRetractationUrgents > 0
                            let couleurActif: Color = {
                                if p == .incidents { return KargoPalette.carmin }
                                if urgenceRetours { return KargoPalette.ambre }
                                return Color.accentColor
                            }()
                            Button {
                                KargoHaptics.selection()
                                withAnimation(animKargo) { pill = p }
                            } label: {
                                HStack(spacing: 5) {
                                    Text(p.rawValue)
                                        .font(.caption.weight(.semibold))
                                    if urgenceRetours {
                                        Text("\(nbRetractationUrgents)")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(actif ? couleurActif : .white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(actif ? Color.white : KargoPalette.carmin, in: .capsule)
                                    }
                                }
                                .foregroundStyle(actif ? .white : (urgenceRetours ? KargoPalette.ambre : .primary))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background {
                                    if actif {
                                        Capsule().fill(couleurActif)
                                            .matchedGeometryEffect(id: "pillActive", in: pillNS)
                                    } else if urgenceRetours {
                                        Capsule()
                                            .fill(KargoPalette.ambre.opacity(0.14))
                                            .overlay(Capsule().stroke(KargoPalette.ambre.opacity(0.45), lineWidth: 1))
                                    } else {
                                        Capsule().fill(Color(uiColor: .secondarySystemFill))
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(actif ? .isSelected : [])
                        }
                    }
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .scrollClipDisabled()
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 16, trailing: 0))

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
                        Button {
                            afficherAjout = true
                        } label: {
                            // Icône et texte dessinés explicitement en blanc : dans une ligne de List,
                            // l'icône d'un Label reçoit la teinte d'accent (listItemTint) au lieu du
                            // style de premier plan du bouton prominent → « + » bleu sur fond bleu.
                            HStack(spacing: 6) {
                                Image(systemName: "plus")
                                Text("Ajouter un colis")
                            }
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.borderedProminent)
                        .listItemTint(.white)
                        .accessibilityIdentifier("bouton-ajouter-vide")
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 36)
                    .frame(maxWidth: .infinity)
                    .kargoGlassCard(cornerRadius: KargoRayon.primaire)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 12, trailing: 16))
                } else if tri == .eta {
                    ForEach(Array(sectionsParEcheance.enumerated()), id: \.element.groupe.id) { idx, section in
                        Text(section.groupe.rawValue)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: idx == 0 ? 0 : 12, leading: 20, bottom: 8, trailing: 16))
                        ForEach(section.items) { item in
                            ligneColis(item, estSplit: estSplit)
                                .id(item.id)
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
                    .id("bas-liste")
                }
            }
            .listStyle(.plain)
            .listSectionSpacing(0)
            .environment(\.defaultMinListRowHeight, 1)
            .environment(\.defaultMinListHeaderHeight, 0)
            .scrollContentBackground(.hidden)
            .contentMargins(.bottom, 28, for: .scrollContent)
            .refreshable {
                KargoHaptics.impact(.light)
                await store.rafraichirTout()
            }
            .task {
                if ProcessInfo.processInfo.arguments.contains("--scroll-accueil") {
                    try? await Task.sleep(for: .milliseconds(1500))
                    scrollProxy.scrollTo("bas-liste", anchor: .bottom)
                }
            }
            }
        }
        .navigationTitle("Kargo")
        .animation(animKargo, value: liste.map(\.id))
        .animation(animKargo, value: pill)
        .searchable(text: $recherche, prompt: "Nom, n°, boutique, note, code PIN…")
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                if store.gmailStatus.connected {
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
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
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
        .accessibilityLabel("\(store.colisActifs.count) colis en cours, serveur \(libelleEtatServeur.lowercased())")
        .accessibilityHint("Affiche l'état du serveur Kargo")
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle().fill(couleurPastille).frame(width: 9, height: 9)
                Text(libelleEtatServeur).font(.headline)
                Spacer(minLength: 8)
                if let route = store.routeServeurActive {
                    Text(route)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .glassEffect(.regular.tint(Color.accentColor.opacity(0.18)), in: .capsule)
                }
            }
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
                            let etaTexte = c.compteAReboursETA ?? c.statut.libelle
                            let estAujourdhui = etaTexte.localizedCaseInsensitiveContains("aujourd'hui")
                            Text(etaTexte)
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(estAujourdhui ? .primary : .secondary)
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
                            Label("Retour", systemImage: "arrow.uturn.left")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(KargoPalette.indigo)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(KargoPalette.indigo.opacity(0.14), in: .capsule)
                        } else if c.estDansFenetreRetractation, let jours = c.joursRestantsRetractation, jours < 3 || pill == .retours {
                            let couleurRetract: Color = jours <= 1 ? KargoPalette.carmin : (jours < 3 ? KargoPalette.ambre : KargoPalette.indigo)
                            let labelJours = jours == 0 ? "Dernier j." : "Rétract. \(jours)j"
                            Label(labelJours, systemImage: jours < 3 ? "exclamationmark.circle.fill" : "clock")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(couleurRetract)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(couleurRetract.opacity(0.14), in: .capsule)
                        }
                    }
                    if let alerte = c.alerteBlocage {
                        LigneBlocageCarte(alerte: alerte)
                            .transition(.opacity)
                    } else {
                        Text(c.lieuExactAffiche.isEmpty ? c.marchand : c.lieuExactAffiche)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .animation(KargoAnim.layout(reduceMotion), value: c.alerteBlocage)
                Spacer(minLength: 4)
                StatutBadge(statut: c.statut)
            }

            ProgressView(value: min(max(c.progression, 0.05), 1.0))
                .tint(Color.accentColor)
                .animation(animKargo, value: c.progression)

            HStack(spacing: 12) {
                Text(c.transporteur.nom)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 12)
                HStack(spacing: 10) {
                if let pin = c.codeRetrait, !pin.isEmpty {
                    Label(pin, systemImage: "lock.open.fill")
                        .font(.caption2.monospaced().weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: .capsule)
                }
                if let eta = c.compteAReboursETA {
                    let estAujourdhui = eta.localizedCaseInsensitiveContains("aujourd'hui")
                    Text(eta)
                        .contentTransition(.numericText())
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(estAujourdhui ? .primary : .secondary)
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
