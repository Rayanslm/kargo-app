import SwiftUI

private struct MoisArchiveSection: Identifiable {
    let id: String
    let dateReference: Date
    let titre: String
    let items: [Colis]
}

struct ArchivesView: View {
    @Environment(KargoStore.self) private var store
    @State private var recherche = ""
    @State private var colisASupprimer: Colis?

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
        let fmt = Date.FormatStyle(locale: Locale(identifier: "fr_FR")).month(.wide).year()
        var dict: [String: (date: Date, titre: String, items: [Colis])] = [:]
        for item in filtered {
            let ref = item.dateLivraisonReelle ?? item.derniereMaj
            let comps = cal.dateComponents([.year, .month], from: ref)
            let cle = String(format: "%04d-%02d", comps.year ?? 0, comps.month ?? 0)
            let moisDebut = cal.date(from: comps) ?? ref
            let rawTitre = moisDebut.formatted(fmt)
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
        NavigationStack {
            ZStack {
                KargoGlassBackground()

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
                            Section {
                                ForEach(section.items) { item in
                                    NavigationLink {
                                        ColisDetailView(colisId: item.id)
                                    } label: {
                                        HStack(alignment: .top, spacing: 12) {
                                            KargoCarrierMonogram(
                                                transporteur: item.transporteur,
                                                couleurAccent: KargoPalette.couleurTransporteur(item.transporteurId, fallback: item.statutEffectif.couleur),
                                                taille: 42
                                            )
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack(alignment: .top, spacing: 8) {
                                                    Text(item.nom)
                                                        .font(.body.weight(.semibold))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(2)
                                                        .fixedSize(horizontal: false, vertical: true)
                                                        .multilineTextAlignment(.leading)
                                                        .layoutPriority(1)
                                                    Spacer(minLength: 4)
                                                    StatutBadge(statut: item.statutEffectif, compact: true)
                                                        .fixedSize(horizontal: true, vertical: false)
                                                }
                                                Text("\(item.transporteur.nom) · \(item.marchand)")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                HStack(spacing: 6) {
                                                    Text(item.numeroSuivi)
                                                        .font(.caption2.monospaced())
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                    if item.photoTransporteur?.aContenu == true {
                                                        Label("Photo", systemImage: "camera.fill")
                                                            .font(.caption2.weight(.semibold))
                                                            .foregroundStyle(.secondary)
                                                            .fixedSize(horizontal: true, vertical: false)
                                                    }
                                                }
                                            }
                                        }
                                        .padding(14)
                                        .kargoContentCard(cornerRadius: KargoRayon.secondaire)
                                    }
                                    .buttonStyle(.plain)
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                                    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                        Button {
                                            KargoHaptics.success()
                                            store.archiver(item.id, archive: false)
                                        } label: {
                                            Label("Restaurer", systemImage: "arrow.uturn.backward")
                                        }
                                        .tint(KargoPalette.accent)
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            colisASupprimer = item
                                        } label: {
                                            Label("Supprimer", systemImage: "trash")
                                        }
                                    }
                                    .contextMenu {
                                        Button {
                                            store.archiver(item.id, archive: false)
                                        } label: {
                                            Label("Restaurer", systemImage: "arrow.uturn.backward")
                                        }
                                        Button(role: .destructive) {
                                            colisASupprimer = item
                                        } label: {
                                            Label("Supprimer", systemImage: "trash")
                                        }
                                    }
                                }
                            } header: {
                                Text(section.titre)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .textCase(nil)
                                    .padding(.leading, 4)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .kargoMargeBasTabBar()
                }
            }
            .navigationTitle("Archives")
            .searchable(text: $recherche, prompt: "Rechercher un colis archivé")
            .confirmationDialog(
                "Supprimer cette archive ?",
                isPresented: Binding(get: { colisASupprimer != nil }, set: { if !$0 { colisASupprimer = nil } }),
                titleVisibility: .visible
            ) {
                if let cible = colisASupprimer {
                    Button("Supprimer définitivement", role: .destructive) {
                        store.supprimer(cible.id)
                        colisASupprimer = nil
                    }
                }
                Button("Annuler", role: .cancel) { colisASupprimer = nil }
            } message: {
                if let cible = colisASupprimer {
                    Text("« \(cible.nom) » sera supprimé définitivement.")
                }
            }
        }
    }
}
