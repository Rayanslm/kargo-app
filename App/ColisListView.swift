import SwiftUI
import UIKit

private enum FiltreColis: String, CaseIterable, Identifiable {
    case actifs = "En cours"
    case livres = "Livrés"
    case tous = "Tous"
    var id: String { rawValue }
}

private enum SousFiltreKPI: Equatable {
    case aucun
    case enLivraison
    case enTransit
    case incidents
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
    @State private var sousFiltre: SousFiltreKPI = .aucun
    @State private var tri: TriColis = .derniereMaj
    @State private var recherche = ""
    @State private var afficherAjout = false
    @State private var navigationId: UUID?
    @State private var splitSelectionId: UUID?
    @State private var liveManager = LiveActivityManager.shared
    @State private var gmailCandidats: [GmailParcelDTO] = []
    @State private var gmailScanned = 0
    @State private var afficherApercuGmail = false

    private var liste: [Colis] {
        var base: [Colis]
        switch filtre {
        case .actifs: base = store.colisActifs
        case .livres: base = store.colisLivres
        case .tous: base = store.colis.filter { !$0.archive }
        }

        switch sousFiltre {
        case .aucun: break
        case .enLivraison: base = base.filter { $0.statut == .outForDelivery }
        case .enTransit: base = base.filter { $0.statut == .inTransit || $0.statut == .shipped || $0.statut == .ordered }
        case .incidents: base = base.filter { $0.statut == .exception }
        }

        if !recherche.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = recherche.lowercased()
            base = base.filter {
                $0.nom.lowercased().contains(q)
                || $0.marchand.lowercased().contains(q)
                || $0.numeroSuivi.lowercased().contains(q)
                || $0.transporteur.nom.lowercased().contains(q)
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
                            description: Text("Choisis un colis dans la liste pour afficher la carte, le code de retrait et l'historique détaillé.")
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
                // Bannière d'incidents si présent
                if store.nbIncidents > 0 {
                    Button {
                        filtre = .actifs
                        sousFiltre = sousFiltre == .incidents ? .aucun : .incidents
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.title3)
                                .foregroundStyle(KargoPalette.carmin)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(store.nbIncidents) colis avec incident")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(sousFiltre == .incidents ? "Filtre actif — touche pour tout afficher" : "Touche pour vérifier les colis concernés")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: sousFiltre == .incidents ? "xmark.circle.fill" : "chevron.right")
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

                // Hero KPI
                heroCard
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 8, trailing: 16))

                // Segmented filter + indicator
                VStack(spacing: 8) {
                    Picker("Filtre", selection: $filtre) {
                        ForEach(FiltreColis.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: filtre) { _, _ in
                        sousFiltre = .aucun
                    }

                    if sousFiltre != .aucun {
                        HStack {
                            Label(libelleSousFiltre, systemImage: "line.3.horizontal.decrease.circle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Spacer()
                            Button("Réinitialiser") {
                                sousFiltre = .aucun
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 4)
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
                            if estSplit {
                                splitSelectionId = item.id
                            } else {
                                navigationId = item.id
                            }
                        } label: {
                            carteColis(item, estSelectionne: estSplit && splitSelectionId == item.id)
                        }
                        .buttonStyle(.plain)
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
                            Button {
                                UIPasteboard.general.string = item.numeroSuivi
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
                await store.rafraichirTout()
            }
        }
        .navigationTitle("Kargo")
        .searchable(text: $recherche, prompt: "Colis, boutique, n° de suivi…")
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
                    afficherAjout = true
                } label: {
                    Image(systemName: "plus")
                        .fontWeight(.semibold)
                }
                .accessibilityLabel("Ajouter un colis")
            }
        }
    }

    private var libelleSousFiltre: String {
        switch sousFiltre {
        case .aucun: return ""
        case .enLivraison: return "Filtre : En livraison"
        case .enTransit: return "Filtre : En transit"
        case .incidents: return "Filtre : Incidents"
        }
    }

    private func lancerApercuGmail() async {
        do {
            let scan = try await store.analyserGmail(days: 45)
            gmailCandidats = scan.parcels
            gmailScanned = scan.scanned
            afficherApercuGmail = true
        } catch {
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
                    label: "En livraison",
                    couleur: KargoPalette.cyan,
                    icone: "bicycle",
                    actif: filtre == .actifs && sousFiltre == .enLivraison
                ) {
                    filtre = .actifs
                    sousFiltre = sousFiltre == .enLivraison ? .aucun : .enLivraison
                }
                kpiTile(
                    valeur: store.nbEnTransit,
                    label: "En transit",
                    couleur: KargoPalette.ambre,
                    icone: "box.truck.fill",
                    actif: filtre == .actifs && sousFiltre == .enTransit
                ) {
                    filtre = .actifs
                    sousFiltre = sousFiltre == .enTransit ? .aucun : .enTransit
                }
                kpiTile(
                    valeur: store.colisLivres.count,
                    label: "Livrés",
                    couleur: KargoPalette.emeraude,
                    icone: "checkmark.seal.fill",
                    actif: filtre == .livres
                ) {
                    sousFiltre = .aucun
                    filtre = filtre == .livres ? .actifs : .livres
                }
            }
        }
        .padding(18)
        .kargoGlassCard(cornerRadius: 26)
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
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(couleur.opacity(actif ? 0.22 : 0.10), in: .rect(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(actif ? couleur : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func carteColis(_ c: Colis, estSelectionne: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: c.transporteur.symbole)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(
                        LinearGradient(
                            colors: [c.statut.couleur, c.statut.couleur.opacity(0.72)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: .rect(cornerRadius: 14, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(c.nom)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if c.sourceEmail {
                            Image(systemName: "envelope.fill")
                                .font(.caption2)
                                .foregroundStyle(Color.accentColor)
                        }
                        if c.aUnCodeRetrait {
                            Image(systemName: "lock.open.fill")
                                .font(.caption2)
                                .foregroundStyle(KargoPalette.ambre)
                        }
                        if c.estDemo {
                            Text("Démo")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(0.08), in: .capsule)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text("\(c.transporteur.nom) · \(c.marchand)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if liveManager.estEpingle(c) {
                    Image(systemName: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            ProgressView(value: min(max(c.progression, 0.05), 1.0))
                .tint(c.statut.couleur)

            HStack {
                StatutBadge(statut: c.statut)
                Spacer()
                if let eta = c.etaTexte, !eta.isEmpty {
                    Text(eta)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if !c.lieuActuel.isEmpty {
                    Label(c.lieuActuel, systemImage: "mappin")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
