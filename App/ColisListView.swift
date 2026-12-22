import SwiftUI

private enum FiltreColis: String, CaseIterable, Identifiable {
    case actifs = "En cours"
    case livres = "Livrés"
    case tous = "Tous"
    var id: String { rawValue }
}

struct ColisListView: View {
    @Environment(KargoStore.self) private var store
    @State private var filtre: FiltreColis = .actifs
    @State private var recherche = ""
    @State private var afficherAjout = false
    @State private var navigationId: UUID?
    @State private var liveManager = LiveActivityManager.shared

    private var liste: [Colis] {
        let base: [Colis]
        switch filtre {
        case .actifs: base = store.colisActifs
        case .livres: base = store.colisLivres
        case .tous: base = store.colis.filter { !$0.archive }.sorted { $0.derniereMaj > $1.derniereMaj }
        }
        if recherche.trimmingCharacters(in: .whitespaces).isEmpty { return base }
        let q = recherche.lowercased()
        return base.filter {
            $0.nom.lowercased().contains(q)
            || $0.marchand.lowercased().contains(q)
            || $0.numeroSuivi.lowercased().contains(q)
            || $0.transporteur.nom.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                KargoGlassBackground()

                ScrollView {
                    VStack(spacing: 16) {
                        heroCard

                        Picker("Filtre", selection: $filtre) {
                            ForEach(FiltreColis.allCases) { f in
                                Text(f.rawValue).tag(f)
                            }
                        }
                        .pickerStyle(.segmented)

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
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(liste) { item in
                                    NavigationLink {
                                        ColisDetailView(colisId: item.id)
                                    } label: {
                                        carteColis(item)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button {
                                            Task {
                                                let msg = await liveManager.basculer(item)
                                                store.afficherBandeau(msg)
                                            }
                                        } label: {
                                            let epingle = liveManager.estEpingle(item)
                                            Label(epingle ? "Retirer la Live Activity" : "Épingler (Live Activity)", systemImage: epingle ? "pin.slash" : "pin")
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
                        }

                        if store.aDesDemos {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles")
                                    .foregroundStyle(KargoPalette.cobalt)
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
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("Kargo")
            .searchable(text: $recherche, prompt: "Colis, boutique, n° de suivi…")
            .refreshable {
                await store.rafraichirTout()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if store.gmailStatus.connected {
                        Button {
                            Task {
                                do { _ = try await store.synchroniserGmail() }
                                catch { store.afficherBandeau(error.localizedDescription) }
                            }
                        } label: {
                            if store.enSyncGmail {
                                ProgressView()
                            } else {
                                Image(systemName: "envelope.arrow.triangle.branch")
                            }
                        }
                        .accessibilityLabel("Synchroniser Gmail")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        afficherAjout = true
                    } label: {
                        Image(systemName: "plus")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel("Ajouter un colis")
                }
            }
            .sheet(isPresented: $afficherAjout) {
                AjouterColisView()
            }
            .navigationDestination(item: $navigationId) { id in
                ColisDetailView(colisId: id)
            }
            .onChange(of: store.colisSelectionnePourDetail) { _, newValue in
                if let id = newValue {
                    navigationId = id
                    store.colisSelectionnePourDetail = nil
                }
            }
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
                    Text(store.serveurEnLigne == true ? "mini-PC" : (store.serveurEnLigne == false ? "Hors ligne" : "Connexion…"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.06), in: .capsule)
            }

            HStack(spacing: 10) {
                kpiTile(valeur: store.nbEnLivraison, label: "En livraison", couleur: KargoPalette.cyan, icone: "bicycle")
                kpiTile(valeur: store.nbEnTransit, label: "En transit", couleur: KargoPalette.ambre, icone: "box.truck.fill")
                kpiTile(valeur: store.colisLivres.count, label: "Livrés", couleur: KargoPalette.emeraude, icone: "checkmark.seal.fill")
            }
        }
        .padding(18)
        .kargoGlassCard(cornerRadius: 26)
    }

    private func kpiTile(valeur: Int, label: String, couleur: Color, icone: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icone)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(couleur)
                Spacer()
            }
            Text("\(valeur)")
                .font(.title2.weight(.semibold).monospacedDigit())
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(couleur.opacity(0.10), in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func carteColis(_ c: Colis) -> some View {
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
                                .foregroundStyle(KargoPalette.cobalt)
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
                        .foregroundStyle(KargoPalette.cobalt)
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
    }
}
