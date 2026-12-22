import SwiftUI
import UIKit

private enum FiltreColis: String, CaseIterable, Identifiable {
    case actifs = "En cours"
    case livres = "Livrés"
    case tous = "Tous"
    var id: String { rawValue }
}

private enum SousFiltrePill: String, CaseIterable, Identifiable {
    case tous = "Tous"
    case enTransit = "En transit"
    case enLivraison = "Livraison / Relais"
    case incidents = "Incidents"
    case retours = "Retours"
    var id: String { rawValue }
}

private enum TriColis: String, CaseIterable, Identifiable {
    case derniereMaj = "Dernière mise à jour"
    case eta = "Livraison la plus proche"
    case transporteur = "Transporteur"
    case ajoutRecent = "Ajout récent"
    var id: String { rawValue }
}

struct ColisListView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var filtre: FiltreColis = .actifs
    @State private var pill: SousFiltrePill = .tous
    @State private var tri: TriColis = .derniereMaj
    @State private var recherche = ""
    @State private var afficherAjout = false
    @State private var navigationId: UUID?
    @State private var splitSelectionId: UUID?
    @State private var liveManager = LiveActivityManager.shared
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
        if pill == .retours {
            base = store.colis.filter {
                !$0.archive && ($0.estRetour || $0.estDansFenetreRetractation)
            }
        } else {
            switch filtre {
            case .actifs: base = store.colisActifs
            case .livres: base = store.colisLivres
            case .tous: base = store.colis.filter { !$0.archive }
            }

            switch pill {
            case .tous: break
            case .enLivraison:
                base = base.filter { $0.statut == .outForDelivery || $0.aUnCodeRetrait }
            case .enTransit:
                base = base.filter { $0.statut == .inTransit || $0.statut == .shipped || $0.statut == .ordered }
            case .incidents:
                base = base.filter { $0.statut == .exception }
            case .retours:
                break
            }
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
        .onChange(of: store.colisSelectionnePourDetail, initial: true) { _, newValue in
            if let id = newValue {
                if sizeClass == .regular {
                    splitSelectionId = id
                } else {
                    navigationId = id
                }
                store.colisSelectionnePourDetail = nil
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
                    .background(KargoPalette.ambre.opacity(0.14), in: .rect(cornerRadius: 20, style: .continuous))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                }

                // Bannière incidents si présent
                if store.nbIncidents > 0 {
                    Button {
                        KargoHaptics.impact(.light)
                        filtre = .actifs
                        pill = pill == .incidents ? .tous : .incidents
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
                        .background(KargoPalette.carmin.opacity(0.12), in: .rect(cornerRadius: 20, style: .continuous))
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
                            filtre = .actifs
                            pill = .retours
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .foregroundStyle(KargoPalette.ambre)
                                .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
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

                // Hero KPI
                heroCard
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 8, trailing: 16))

                // Segmented + barre de pills Liquid Glass
                VStack(spacing: 10) {
                    Picker("Filtre", selection: $filtre) {
                        ForEach(FiltreColis.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: filtre) { _, _ in
                        pill = .tous
                        KargoHaptics.selection()
                    }

                    if filtre == .actifs || filtre == .tous {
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
                                        .padding(.horizontal, 13)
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
                                                Capsule().fill(Color.primary.opacity(0.06))
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))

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
                            Label("Ajouter un colis", systemImage: "plus")
                                .fontWeight(.semibold)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 36)
                    .frame(maxWidth: .infinity)
                    .kargoGlassCard(cornerRadius: 24)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 12, trailing: 16))
                } else {
                    ForEach(liste) { item in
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
                        .transition(.opacity.combined(with: .move(edge: .bottom)).combined(with: .scale(scale: 0.98)))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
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
                    .kargoGlassCard(cornerRadius: 16)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 20, trailing: 16))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                KargoHaptics.impact(.light)
                await store.rafraichirTout()
            }
        }
        .navigationTitle("Kargo")
        .animation(animKargo, value: liste.map(\.id))
        .animation(animKargo, value: filtre)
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

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tes livraisons")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("\(store.colisActifs.count) en cours")
                        .font(.title2.weight(.semibold))
                        .contentTransition(.numericText(value: Double(store.colisActifs.count)))
                        .animation(animKargo, value: store.colisActifs.count)
                }
                Spacer()
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.serveurEnLigne == true ? KargoPalette.emeraude : (store.serveurEnLigne == false ? KargoPalette.ambre : Color.secondary))
                        .frame(width: 8, height: 8)
                    Text(store.serveurEnLigne == true ? store.nomConnexionServeur : (store.serveurEnLigne == false ? "Hors ligne" : "Connexion…"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.06), in: .capsule)
            }

            HStack(spacing: 10) {
                kpiTile(
                    valeur: store.nbEnLivraison,
                    label: "Livraison",
                    couleur: KargoPalette.cyan,
                    icone: "bicycle",
                    actif: filtre == .actifs && pill == .enLivraison
                ) {
                    KargoHaptics.selection()
                    filtre = .actifs
                    pill = pill == .enLivraison ? .tous : .enLivraison
                }
                kpiTile(
                    valeur: store.nbEnTransit,
                    label: "En transit",
                    couleur: KargoPalette.ambre,
                    icone: "box.truck.fill",
                    actif: filtre == .actifs && pill == .enTransit
                ) {
                    KargoHaptics.selection()
                    filtre = .actifs
                    pill = pill == .enTransit ? .tous : .enTransit
                }
                kpiTile(
                    valeur: store.colisLivres.count,
                    label: "Livrés",
                    couleur: KargoPalette.emeraude,
                    icone: "checkmark.seal.fill",
                    actif: filtre == .livres
                ) {
                    KargoHaptics.selection()
                    pill = .tous
                    filtre = filtre == .livres ? .actifs : .livres
                }
            }
        }
        .padding(18)
        .kargoGlassCard(cornerRadius: 24)
    }

    private func kpiTile(valeur: Int, label: String, couleur: Color, icone: String, actif: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: icone)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(couleur)
                    Spacer()
                }
                Text("\(valeur)")
                    .font(.title3.weight(.bold).monospacedDigit())
                    .contentTransition(.numericText(value: Double(valeur)))
                    .animation(animKargo, value: valeur)
                    .foregroundStyle(.primary)
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                actif ? couleur.opacity(0.18) : Color.primary.opacity(0.05),
                in: .rect(cornerRadius: 16, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    private func carteColis(_ c: Colis, estSelectionne: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(c.statut.couleur.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: c.transporteur.symbole)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(c.statut.couleur)
                        .symbolEffect(.pulse, options: .repeating, isActive: c.statut == .outForDelivery && !reduceMotion)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(c.nom)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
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
                    Text("\(c.transporteur.nom) · \(c.marchand)")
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

            HStack(spacing: 8) {
                if !c.lieuExactAffiche.isEmpty {
                    Label(c.lieuExactAffiche, systemImage: c.coordonneePointRelais != nil ? "mappin.circle.fill" : "mappin")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let pin = c.codeRetrait, !pin.isEmpty {
                    Label(pin, systemImage: "lock.open.fill")
                        .font(.caption2.monospaced().weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: .capsule)
                }
                if let eta = c.compteAReboursETA {
                    Text(eta)
                        .contentTransition(.numericText())
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(c.statut.couleur)
                        .lineLimit(1)
                }
            }
        }
        .padding(16)
        .kargoGlassCard(cornerRadius: 22, interactive: true)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(estSelectionne ? Color.accentColor : Color.clear, lineWidth: 2)
        )
    }
}


/// Retour tactile léger au toucher des cartes (respecte Réduire les animations).
struct CartePressionStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
