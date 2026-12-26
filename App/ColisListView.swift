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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var tri: TriColis = .intelligent
    @State private var recherche = ""
    @State private var afficherAjout = false
    @State private var colisGuichet: Colis?
    @State private var navigationId: UUID?
    @State private var splitSelectionId: UUID?
    @State private var heroIndex = 0
    @State private var liveManager = LiveActivityManager.shared
    @State private var afficherEtatServeur = false
    @State private var testServeurEnCours = false
    @State private var gmailCandidats: [GmailParcelDTO] = []
    @State private var gmailScanned = 0
    @State private var afficherApercuGmail = false

    private var animKargo: Animation? {
        reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.84)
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

    private var colisHeroCourant: Colis? {
        guard !colisHero.isEmpty else { return nil }
        let idx = min(max(heroIndex, 0), colisHero.count - 1)
        return colisHero[idx]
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
        .sheet(isPresented: $afficherAjout) {
            AjouterColisView()
        }
        .sheet(isPresented: $afficherApercuGmail) {
            GmailImportPreviewSheet(candidats: gmailCandidats, scannedCount: gmailScanned)
        }
        .sheet(item: $colisGuichet) { c in
            GuichetPassView(colis: c)
        }
        .onChange(of: colisHero.count) { _, nouveauTotal in
            if nouveauTotal == 0 {
                heroIndex = 0
            } else if heroIndex >= nouveauTotal {
                heroIndex = nouveauTotal - 1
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

    private func contenuListe(estSplit: Bool) -> some View {
        ZStack {
            KargoGlassBackground()

            List {
                bannieresPrioritaires(estSplit: estSplit)

                // Carte vedette Boarding-Pass Liquid Glass (paginée 1 / N)
                if recherche.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    heroBoardingPass(estSplit: estSplit)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 10, trailing: 16))
                }

                if liste.isEmpty {
                    etatVideListe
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
                            enteteSection(section.groupe.rawValue, compteur: section.items.count)
                        }
                    }
                } else {
                    Section {
                        ForEach(liste) { item in
                            ligneColis(item, estSplit: estSplit)
                        }
                    } header: {
                        enteteSection(
                            recherche.isEmpty ? "Tous vos colis" : "Résultats",
                            compteur: liste.count,
                            detail: tri == .intelligent ? nil : tri.rawValue
                        )
                    }
                }

                if store.aDesDemos {
                    banniereDemos
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 24, trailing: 16))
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
        .searchable(text: $recherche, prompt: "Nom, n°, boutique, lieu, code PIN…")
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

    // MARK: - Bannières prioritaires

    @ViewBuilder
    private func bannieresPrioritaires(estSplit: Bool) -> some View {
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
                .glassEffect(.regular.tint(KargoPalette.carmin.opacity(0.18)).interactive(), in: .rect(cornerRadius: KargoRayon.secondaire, style: .continuous))
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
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
                .glassEffect(.regular, in: .capsule)
            }
            .buttonStyle(CartePressionStyle())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        }
    }

    // MARK: - Hero Boarding-Pass Liquid Glass paginé (1 / N)

    @ViewBuilder
    private func heroBoardingPass(estSplit: Bool) -> some View {
        if let c = colisHeroCourant {
            let total = colisHero.count
            let idxCourant = min(max(heroIndex, 0), max(total - 1, 0))
            let couleurTransporteur = KargoPalette.couleurTransporteur(c.transporteurId, fallback: c.statut.couleur)

            VStack(alignment: .leading, spacing: 0) {
                // En-tête du Boarding-Pass : étiquette + pastille état moteur + sélecteur 1 / N
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(c.statut.couleur)
                            .frame(width: 7, height: 7)
                        Text(idxCourant == 0 ? "PRIORITAIRE" : "EN COURS")
                            .font(.caption2.weight(.bold))
                            .tracking(0.6)
                            .foregroundStyle(c.statut.couleur)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    Spacer(minLength: 8)

                    pastilleServeur

                    if total > 1 {
                        HStack(spacing: 2) {
                            Button {
                                KargoHaptics.selection()
                                withAnimation(KargoAnim.interaction(reduceMotion)) {
                                    heroIndex = (idxCourant - 1 + total) % total
                                }
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.caption2.weight(.bold))
                                    .frame(width: 24, height: 24)
                                    .contentShape(.circle)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Colis vedette précédent")

                            Text("\(idxCourant + 1)/\(total)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 26)
                                .contentTransition(.numericText(value: Double(idxCourant + 1)))

                            Button {
                                KargoHaptics.selection()
                                withAnimation(KargoAnim.interaction(reduceMotion)) {
                                    heroIndex = (idxCourant + 1) % total
                                }
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .frame(width: 24, height: 24)
                                    .contentShape(.circle)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Colis vedette suivant")
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(KargoPalette.surfaceSubtile, in: .capsule)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 14)

                // Corps principal cliquable vers la fiche colis
                Button {
                    ouvrirColis(c.id, estSplit: estSplit)
                } label: {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 14) {
                            KargoCarrierMonogram(
                                transporteur: c.transporteur,
                                couleurAccent: couleurTransporteur,
                                taille: 48,
                                estLive: c.statut == .outForDelivery
                            )

                            VStack(alignment: .leading, spacing: 3) {
                                Text(c.nom)
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 5) {
                                    Text(c.transporteur.nom)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    if !c.marchand.isEmpty && c.marchand.lowercased() != c.transporteur.nom.lowercased() {
                                        Text("· \(c.marchand)")
                                            .font(.subheadline)
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                                .minimumScaleFactor(0.85)
                            }
                            .layoutPriority(1)

                            Spacer(minLength: 8)

                            VStack(alignment: .trailing, spacing: 2) {
                                Text(c.compteAReboursETA ?? c.statut.libelleCourt)
                                    .font(.system(.headline, design: .rounded, weight: .bold).monospacedDigit())
                                    .foregroundStyle(c.statut.couleur)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .contentTransition(.numericText())
                                if let creneau = c.suiviLivreur?.creneau, !creneau.isEmpty {
                                    Text(creneau)
                                        .font(.caption2.weight(.medium).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                } else {
                                    Text("\(Int((c.progression * 100).rounded())) %")
                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                        }
                        .padding(.horizontal, 18)

                        BoardingPassDivider(couleur: couleurTransporteur.opacity(0.24))

                        KargoRouteRail(colis: c)
                            .padding(.horizontal, 18)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Ouvre la fiche du colis")

                // Barre d'actions rapides 1-tap en pied de Boarding-Pass
                HStack(spacing: 8) {
                    if c.aUnCodeRetrait || c.estEnPointRelais {
                        Button {
                            KargoHaptics.impact(.light)
                            colisGuichet = c
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "qrcode")
                                Text("Guichet")
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.accentColor, in: .capsule)
                        }
                        .buttonStyle(.plain)
                    }

                    if c.photoTransporteur?.aContenu == true {
                        Button {
                            ouvrirColis(c.id, estSplit: estSplit)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "camera.fill")
                                Text("Photo")
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KargoPalette.emeraude)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(KargoPalette.emeraude.opacity(0.14), in: .capsule)
                        }
                        .buttonStyle(.plain)
                    } else if c.statut == .outForDelivery, let drv = c.suiviLivreur, drv.aInfosUtiles {
                        HStack(spacing: 4) {
                            Image(systemName: drv.coordonnee != nil ? "location.fill" : "box.truck.fill")
                            Text(drv.arretsRestants.map { "\($0) arrêt\($0 > 1 ? "s" : "")" } ?? "Suivi live")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KargoPalette.emeraude)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(KargoPalette.emeraude.opacity(0.14), in: .capsule)
                    }

                    Spacer(minLength: 4)

                    Button {
                        ouvrirColis(c.id, estSplit: estSplit)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Ouvrir")
                                .font(.caption.weight(.semibold))
                            Image(systemName: "arrow.right")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(KargoPalette.surfaceSubtile, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kargoHeroCard(tint: couleurTransporteur, cornerRadius: KargoRayon.primaire)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("PROCHAINE LIVRAISON")
                        .font(.caption2.weight(.bold))
                        .tracking(0.6)
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    pastilleServeur
                }
                Text("Rien en route pour l'instant")
                    .font(.title3.weight(.bold))
                Text("Ajoute un numéro de suivi ou synchronise Gmail : ton prochain colis s'affichera ici avec sa carte et sa preuve photo.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .kargoHeroCard(tint: Color.accentColor, cornerRadius: KargoRayon.primaire)
        }
    }

    // MARK: - En-tête de section & États

    private func enteteSection(_ titre: String, compteur: Int, detail: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(titre)
                .font(.footnote.weight(.bold))
                .foregroundStyle(.secondary)
            Text("\(compteur)")
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(KargoPalette.surfaceSubtile, in: .capsule)
            Spacer()
            if let detail {
                Text(detail)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.tertiary)
            }
        }
        .textCase(nil)
        .padding(.horizontal, 4)
        .padding(.top, 2)
        .padding(.bottom, 2)
    }

    private var etatVideListe: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 60, height: 60)
                Image(systemName: "shippingbox")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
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
                Label("Ajouter un colis", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .padding(.top, 4)
        }
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
        .kargoContentCard(cornerRadius: KargoRayon.primaire)
    }

    private var banniereDemos: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(Color.accentColor)
            Text("Des colis de démonstration sont affichés.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Retirer") {
                withAnimation(.snappy) { store.supprimerDemos() }
            }
            .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .kargoContentCard(cornerRadius: KargoRayon.secondaire)
    }

    // MARK: - Ligne & Carte de colis (calme, haute densité lisible)

    private func ligneColis(_ item: Colis, estSplit: Bool) -> some View {
        Button {
            ouvrirColis(item.id, estSplit: estSplit)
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

    private func carteColis(_ c: Colis, estSelectionne: Bool) -> some View {
        let couleurTransporteur = KargoPalette.couleurTransporteur(c.transporteurId, fallback: c.statut.couleur)

        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 12) {
                KargoCarrierMonogram(
                    transporteur: c.transporteur,
                    couleurAccent: couleurTransporteur,
                    taille: 42,
                    estLive: c.statut == .outForDelivery
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(c.nom)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .minimumScaleFactor(0.88)

                        if liveManager.estEpingle(c) {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(Color.accentColor)
                        }
                        if c.estRetour {
                            Text("Retour")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(KargoPalette.indigo)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(KargoPalette.indigo.opacity(0.14), in: .capsule)
                        } else if c.estDansFenetreRetractation, let jours = c.joursRestantsRetractation, jours < 3 {
                            let couleurRetract: Color = jours <= 1 ? KargoPalette.carmin : KargoPalette.ambre
                            Text(jours == 0 ? "Dernier j." : "Rétract. \(jours)j")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(couleurRetract)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(couleurRetract.opacity(0.14), in: .capsule)
                        }
                    }

                    HStack(spacing: 4) {
                        Image(systemName: c.estEnPointRelais ? "mappin.circle.fill" : "location.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                        Text(c.lieuExactAffiche.isEmpty ? c.marchand : c.lieuExactAffiche)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                StatutBadge(statut: c.statut, compact: true)
            }

            KargoMiniRail(progression: c.progression, couleur: c.statut.couleur)
                .animation(animKargo, value: c.progression)

            HStack(spacing: 8) {
                Text(c.transporteur.nom)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    if c.photoTransporteur?.aContenu == true {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(KargoPalette.emeraude)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(KargoPalette.emeraude.opacity(0.14), in: .capsule)
                            .accessibilityLabel("Photo de livraison disponible")
                    }

                    if c.statut == .outForDelivery, let drv = c.suiviLivreur, drv.aInfosUtiles {
                        HStack(spacing: 3) {
                            Image(systemName: drv.coordonnee != nil ? "location.fill" : "box.truck.fill")
                            Text(drv.arretsRestants.map { "\($0) arr." } ?? (drv.creneau ?? "Live"))
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(KargoPalette.emeraude)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(KargoPalette.emeraude.opacity(0.14), in: .capsule)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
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
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    if let pin = c.codeRetrait, !pin.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.open.fill")
                            Text(pin)
                        }
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: .capsule)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    if let eta = c.compteAReboursETA {
                        Text(eta)
                            .contentTransition(.numericText())
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(c.statut.couleur)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
        .padding(15)
        .kargoContentCard(cornerRadius: KargoRayon.secondaire)
        .overlay(
            RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous)
                .stroke(estSelectionne ? Color.accentColor : Color.clear, lineWidth: 2)
        )
    }

    // MARK: - Gmail & Pastille état moteur / serveur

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
                Circle()
                    .fill(couleurPastille)
                    .frame(width: 7, height: 7)
                Text("\(store.colisActifs.count) en cours")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(store.colisActifs.count)))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(KargoPalette.surfaceSubtile, in: .capsule)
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
                Circle().fill(couleurPastille).frame(width: 9, height: 9)
                Text(libelleEtatServeur).font(.headline)
                Spacer(minLength: 8)
                if !store.serveurPersonnelActive {
                    Text("Kargo 2.1")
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
