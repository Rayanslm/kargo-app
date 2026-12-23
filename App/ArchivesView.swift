import SwiftUI

private struct MoisArchiveSection: Identifiable {
    let id: String
    let dateReference: Date
    let titre: String
    let items: [Colis]
}

struct ArchivesView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.ouvrirReglages) private var ouvrirReglages
    @State private var recherche = ""
    @State private var splitSelectionId: UUID?

    private var rechercheActive: Bool {
        !recherche.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var filtered: [Colis] {
        let base = store.colisArchives
        guard rechercheActive else { return base }
        let q = recherche.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return base.filter {
            $0.nom.lowercased().contains(q)
            || $0.marchand.lowercased().contains(q)
            || $0.numeroSuivi.lowercased().contains(q)
            || $0.transporteur.nom.lowercased().contains(q)
        }
    }

    private var sectionsParMois: [MoisArchiveSection] {
        let cal = Calendar.current
        var dict: [String: (date: Date, titre: String, items: [Colis])] = [:]
        for item in filtered {
            let ref = item.dateLivraisonReelle ?? item.derniereMaj
            let comps = cal.dateComponents([.year, .month], from: ref)
            let cle = String(format: "%04d-%02d", comps.year ?? 0, comps.month ?? 0)
            let moisDebut = cal.date(from: comps) ?? ref
            let rawTitre = moisDebut.formatted(KargoFormat.moisAnneeFR)
            let titre = rawTitre.prefix(1).uppercased() + rawTitre.dropFirst()
            if var exist = dict[cle] {
                exist.items.append(item)
                dict[cle] = exist
            } else {
                dict[cle] = (date: moisDebut, titre: titre, items: [item])
            }
        }
        return dict.map { key, val in
            MoisArchiveSection(
                id: key,
                dateReference: val.date,
                titre: val.titre,
                items: val.items.sorted { ($0.dateLivraisonReelle ?? $0.derniereMaj) > ($1.dateLivraisonReelle ?? $1.derniereMaj) }
            )
        }
        .sorted { $0.dateReference > $1.dateReference }
    }

    var body: some View {
        if sizeClass == .regular {
            NavigationSplitView {
                listeContenu(estSplit: true)
            } detail: {
                if let id = splitSelectionId, store.colis.contains(where: { $0.id == id }) {
                    ColisDetailView(colisId: id)
                } else {
                    ContentUnavailableView(
                        "Sélectionne une archive",
                        systemImage: "archivebox",
                        description: Text("Choisis un colis archivé pour consulter son historique.")
                    )
                }
            }
        } else {
            NavigationStack {
                listeContenu(estSplit: false)
            }
        }
    }

    private func listeContenu(estSplit: Bool) -> some View {
        Group {
            if filtered.isEmpty {
                if rechercheActive {
                    ContentUnavailableView.search(text: recherche)
                } else {
                    ContentUnavailableView(
                        "Aucune archive",
                        systemImage: "archivebox",
                        description: Text("Les colis archivés apparaîtront ici. Tu peux les restaurer à tout moment.")
                    )
                }
            } else {
                List {
                    ForEach(sectionsParMois) { section in
                        Section(section.titre) {
                            ForEach(section.items) { item in
                                ligneArchive(item, estSplit: estSplit)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(16)
            }
        }
        .navigationTitle("Archives")
        .searchable(text: $recherche, prompt: "Rechercher dans les archives…")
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
        }
    }

    @ViewBuilder
    private func ligneArchive(_ item: Colis, estSplit: Bool) -> some View {
        if estSplit {
            Button {
                splitSelectionId = item.id
            } label: {
                contenuLigneArchive(item)
            }
            .buttonStyle(.plain)
            .listRowBackground(splitSelectionId == item.id ? Color.accentColor.opacity(0.12) : nil)
            .modifier(ArchiveSwipeActions(store: store, item: item))
        } else {
            NavigationLink {
                ColisDetailView(colisId: item.id)
            } label: {
                contenuLigneArchive(item)
            }
            .modifier(ArchiveSwipeActions(store: store, item: item))
        }
    }

    private func contenuLigneArchive(_ item: Colis) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(item.statut.couleur.opacity(0.14))
                    .frame(width: 36, height: 36)
                Image(systemName: item.statut.symbole)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(item.statut.couleur)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.nom)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text("\(item.transporteur.nom) · \(item.marchand)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(item.numeroSuivi)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            StatutBadge(statut: item.statut)
        }
        .padding(.vertical, 8)
    }
}

private struct ArchiveSwipeActions: ViewModifier {
    let store: KargoStore
    let item: Colis

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button {
                    KargoHaptics.success()
                    store.archiver(item.id, archive: false)
                } label: {
                    Label("Restaurer", systemImage: "arrow.uturn.backward")
                }
                .tint(Color.accentColor)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) {
                    store.supprimer(item.id)
                } label: {
                    Label("Supprimer", systemImage: "trash")
                }
            }
    }
}
