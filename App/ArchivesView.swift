import SwiftUI

struct ArchivesView: View {
    @Environment(KargoStore.self) private var store
    @State private var recherche = ""

    private var filtered: [Colis] {
        let base = store.colisArchives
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

                if filtered.isEmpty {
                    ContentUnavailableView(
                        "Aucune archive",
                        systemImage: "archivebox",
                        description: Text("Les colis livrés ou archivés apparaîtront ici.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(filtered) { item in
                                NavigationLink {
                                    ColisDetailView(colisId: item.id)
                                } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: item.statut.symbole)
                                            .font(.title3.weight(.semibold))
                                            .foregroundStyle(item.statut.couleur)
                                            .frame(width: 44, height: 44)
                                            .background(item.statut.couleur.opacity(0.14), in: .rect(cornerRadius: 12, style: .continuous))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.nom)
                                                .font(.headline)
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Text("\(item.transporteur.nom) · \(item.marchand)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                            Text(item.numeroSuivi)
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(14)
                                    .kargoGlassCard(cornerRadius: 20, interactive: true)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    if item.archive {
                                        Button {
                                            store.archiver(item.id, archive: false)
                                        } label: {
                                            Label("Restaurer", systemImage: "arrow.uturn.backward")
                                        }
                                    }
                                    Button(role: .destructive) {
                                        store.supprimer(item.id)
                                    } label: {
                                        Label("Supprimer", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationTitle("Archives")
            .searchable(text: $recherche, prompt: "Rechercher un colis livré")
        }
    }
}
