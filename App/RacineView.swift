import SwiftUI
import UIKit

enum KargoOnglet: Hashable {
    case colis
    case carte
    case archives
    case recherche
}

private struct OuvrirReglagesKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var ouvrirReglages: () -> Void {
        get { self[OuvrirReglagesKey.self] }
        set { self[OuvrirReglagesKey.self] = newValue }
    }
}

struct RacineView: View {
    @Environment(KargoStore.self) private var store
    @State private var onglet: KargoOnglet = .colis
    @State private var afficherReglages = false
    @State private var captureFeuille: String?
    @State private var captureTransporteur = "auto"

    private func iconeBandeau(_ msg: String) -> (String, Color) {
        let low = msg.lowercased()
        if low.contains("impossible") || low.contains("injoignable") || low.contains("erreur") || low.contains("échou") || low.contains("invalide") || low.contains("déjà suivi") || low.contains("corrompue") {
            return ("exclamationmark.triangle.fill", KargoPalette.ambre)
        }
        if low.contains("copié") || low.contains("ajouté") || low.contains("actualisé") || low.contains("épinglé") || low.contains("enregistr") || low.contains("succès") || low.contains("synchronis") || low.contains("restauré") {
            return ("checkmark.circle.fill", KargoPalette.emeraude)
        }
        return ("info.circle.fill", Color.accentColor)
    }

    var body: some View {
        TabView(selection: $onglet) {
            Tab("Colis", systemImage: "shippingbox.fill", value: KargoOnglet.colis) {
                ColisListView()
            }
            Tab("Carte", systemImage: "map.fill", value: KargoOnglet.carte) {
                CarteColisView()
            }
            Tab("Archives", systemImage: "archivebox.fill", value: KargoOnglet.archives) {
                ArchivesView()
            }
            Tab(value: KargoOnglet.recherche, role: .search) {
                KargoRechercheView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .environment(\.ouvrirReglages) { afficherReglages = true }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let bandeau = store.bandeau {
                let (icone, couleur) = iconeBandeau(bandeau)
                HStack(spacing: 8) {
                    Image(systemName: icone)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(couleur)
                    Text(bandeau)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .onTapGesture {
                    withAnimation(.snappy(duration: 0.24)) {
                        store.bandeau = nil
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(bandeau)
                .accessibilityAddTraits(.isStaticText)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.28), value: store.bandeau)
        .onChange(of: store.bandeau) { _, msg in
            if let msg, !msg.isEmpty {
                UIAccessibility.post(notification: .announcement, argument: msg)
            }
        }
        .onChange(of: store.colisSelectionnePourDetail, initial: true) { _, newValue in
            if newValue != nil { onglet = .colis }
        }
        .sheet(isPresented: $afficherReglages) {
            ReglagesView(estFeuille: true)
        }
        .sheet(isPresented: Binding(get: { captureFeuille != nil }, set: { if !$0 { captureFeuille = nil } })) {
            if captureFeuille == "transporteurs" {
                TransporteurPickerSheet(selection: $captureTransporteur)
            } else {
                AjouterColisView()
            }
        }
        .task { await appliquerOngletCapture() }
    }

    /// Uniquement pour les captures CI : --screenshot-tab accueil|carte|archives|recherche|reglages|detail|detail-bas|detail-stagnation|ajouter|transporteurs|vide-retour.
    private func appliquerOngletCapture() async {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--screenshot-tab"), i + 1 < args.count else { return }
        switch args[i + 1] {
        case "carte":
            onglet = .carte
        case "archives":
            onglet = .archives
        case "recherche":
            onglet = .recherche
        case "reglages":
            onglet = .colis
            try? await Task.sleep(for: .milliseconds(500))
            afficherReglages = true
        case "ajouter":
            onglet = .colis
            try? await Task.sleep(for: .milliseconds(500))
            captureFeuille = "ajouter"
        case "vide-retour":
            onglet = .colis
            try? await Task.sleep(for: .milliseconds(700))
            captureFeuille = "ajouter"
            try? await Task.sleep(for: .milliseconds(2200))
            captureFeuille = nil
        case "transporteurs":
            onglet = .colis
            try? await Task.sleep(for: .milliseconds(500))
            captureFeuille = "transporteurs"
        case "detail", "detail-bas":
            onglet = .colis
            try? await Task.sleep(for: .milliseconds(700))
            if let premier = store.colisActifs.first(where: { $0.alerteBlocage?.motif == .douane })
                ?? store.colisActifs.first(where: { $0.alerteBlocage != nil })
                ?? store.colisActifs.first
                ?? store.colis.first {
                store.colisSelectionnePourDetail = premier.id
            }
        case "detail-stagnation":
            onglet = .colis
            try? await Task.sleep(for: .milliseconds(700))
            if let cible = store.colisActifs.first(where: { $0.alerteBlocage?.motif == .sansMouvement })
                ?? store.colisActifs.first
                ?? store.colis.first {
                store.colisSelectionnePourDetail = cible.id
            }
        default:
            onglet = .colis
        }
    }
}

/// Onglet de recherche natif iOS 27 (Tab(role: .search)) couvrant tous les colis : en cours, livrés et archivés.
struct KargoRechercheView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.ouvrirReglages) private var ouvrirReglages
    @State private var requete = ""

    private var requeteNettoyee: String {
        requete.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var resultats: [Colis] {
        let q = requeteNettoyee.lowercased()
        let base = store.colis.sorted { $0.derniereMaj > $1.derniereMaj }
        guard !q.isEmpty else { return Array(base.prefix(20)) }
        return base.filter {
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

    var body: some View {
        NavigationStack {
            Group {
                if resultats.isEmpty {
                    if requeteNettoyee.isEmpty {
                        ContentUnavailableView(
                            "Rechercher un colis",
                            systemImage: "magnifyingglass",
                            description: Text("Cherche par nom, numéro de suivi, marchand, transporteur, point relais ou code PIN.")
                        )
                    } else {
                        ContentUnavailableView.search(text: requeteNettoyee)
                    }
                } else {
                    List {
                        Section(requeteNettoyee.isEmpty ? "Récents" : "Résultats (\(resultats.count))") {
                            ForEach(resultats) { item in
                                NavigationLink {
                                    ColisDetailView(colisId: item.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                                            Text(item.nom)
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(2)
                                            Spacer(minLength: 4)
                                            StatutBadge(statut: item.statut)
                                        }
                                        if let alerte = item.alerteBlocage {
                                            LigneBlocageCarte(alerte: alerte)
                                        } else {
                                            Text("\(item.transporteur.nom) · \(item.marchand)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Text(item.numeroSuivi)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Recherche")
            .searchable(text: $requete, prompt: "Nom, n°, boutique, relais, code PIN…")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        ouvrirReglages()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Réglages")
                }
            }
        }
    }
}
