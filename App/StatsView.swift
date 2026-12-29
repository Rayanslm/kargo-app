import SwiftUI
import Charts

private struct MoisStat: Identifiable {
    let id = UUID()
    let mois: Date
    let label: String
    let count: Int
}

private struct TransporteurStat: Identifiable {
    let id: String
    let transporteur: Transporteur
    let count: Int
}

struct StatsView: View {
    @Environment(KargoStore.self) private var store

    private var tousColis: [Colis] { store.colis }

    private var nbLivres: Int {
        tousColis.filter { $0.statutEffectif == .delivered }.count
    }

    private var nbActifs: Int {
        store.colisActifs.count
    }

    private var nbAvecPhotoPOD: Int {
        tousColis.filter { $0.photoTransporteur?.aContenu == true }.count
    }

    private var tauxLivraison: Int {
        guard !tousColis.isEmpty else { return 0 }
        return Int((Double(nbLivres) / Double(tousColis.count) * 100.0).rounded())
    }

    private var delaiMoyenJours: Double? {
        let durees: [Double] = tousColis.compactMap { c in
            guard let liv = c.dateLivraisonReelle else { return nil }
            let depart = c.etapes.map(\.date).min() ?? c.dateAjout
            let diff = liv.timeIntervalSince(depart) / 86400.0
            return diff >= 0.05 && diff <= 120 ? diff : nil
        }
        guard !durees.isEmpty else { return nil }
        return durees.reduce(0, +) / Double(durees.count)
    }

    private var statsMensuelles: [MoisStat] {
        let cal = Calendar.current
        let now = Date()
        let df = DateFormatter()
        df.locale = Locale(identifier: "fr_FR")
        df.dateFormat = "MMM"

        return (0..<6).reversed().compactMap { offset in
            guard let mois = cal.date(byAdding: .month, value: -offset, to: now),
                  let start = cal.date(from: cal.dateComponents([.year, .month], from: mois)),
                  let end = cal.date(byAdding: .month, value: 1, to: start) else {
                return nil
            }
            let count = tousColis.filter { $0.dateAjout >= start && $0.dateAjout < end }.count
            return MoisStat(mois: start, label: df.string(from: start).capitalized, count: count)
        }
    }

    private var topTransporteurs: [TransporteurStat] {
        var counts: [String: Int] = [:]
        for c in tousColis {
            counts[c.transporteurId, default: 0] += 1
        }
        return counts
            .map { TransporteurStat(id: $0.key, transporteur: Transporteur.trouver($0.key), count: $0.value) }
            .sorted { $0.count > $1.count }
            .prefix(6)
            .map { $0 }
    }

    var body: some View {
        ZStack {
            KargoGlassBackground()

            ScrollView {
                VStack(spacing: 16) {
                    // Carte synthèse façon Apple Forme / Santé
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("APERÇU DE VOS LIVRAISONS")
                                .font(.caption2.weight(.bold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)
                            Text("\(tousColis.count) colis suivis")
                                .font(.system(.title2, design: .rounded, weight: .bold).monospacedDigit())
                            Text("\(nbActifs) en route · \(nbAvecPhotoPOD) preuve\(nbAvecPhotoPOD > 1 ? "s" : "") photo transporteur")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(spacing: 3) {
                            ZStack {
                                Circle()
                                    .stroke(Color.primary.opacity(0.08), lineWidth: 7)
                                Circle()
                                    .trim(from: 0, to: tauxLivraison == 0 ? 0.0 : min(max(Double(tauxLivraison) / 100.0, 0.04), 1.0))
                                    .stroke(
                                        KargoPalette.encre,
                                        style: StrokeStyle(lineWidth: 7, lineCap: .round)
                                    )
                                    .rotationEffect(.degrees(-90))
                                Text("\(tauxLivraison)%")
                                    .font(.system(.caption, design: .rounded, weight: .bold).monospacedDigit())
                            }
                            .frame(width: 56, height: 56)
                            Text(tauxLivraison == 0 ? "Aucun livré" : "Livrés")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(tauxLivraison) pour cent de colis livrés")
                    }
                    .padding(18)
                    .kargoHeroCard(tint: KargoPalette.accent, cornerRadius: KargoRayon.primaire)

                    // Grille KPI 2×2
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        statCard(titre: "En cours", valeur: "\(nbActifs)", icone: "box.truck.fill", couleur: KargoPalette.encre)
                        statCard(titre: "Livrés", valeur: "\(nbLivres)", icone: "checkmark.seal.fill", couleur: KargoPalette.emeraude)
                        statCard(
                            titre: "Délai moyen",
                            valeur: delaiMoyenJours.map { String(format: "%.1f j", $0) } ?? "—",
                            icone: "clock.fill",
                            couleur: KargoPalette.encre
                        )
                        statCard(titre: "Photos POD", valeur: "\(nbAvecPhotoPOD)", icone: "camera.fill", couleur: KargoPalette.encre)
                    }

                    // Graphique mensuel
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Volume mensuel")
                                .font(.headline)
                            Spacer()
                            Text("6 derniers mois")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if tousColis.isEmpty {
                            Text("Ajoute des colis pour voir l'évolution mensuelle.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 28)
                                .frame(maxWidth: .infinity)
                        } else {
                            Chart(statsMensuelles) { item in
                                BarMark(
                                    x: .value("Mois", item.label),
                                    y: .value("Colis", item.count)
                                )
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [KargoPalette.encre.opacity(0.55), KargoPalette.encre.opacity(0.92)],
                                        startPoint: .bottom,
                                        endPoint: .top
                                    )
                                )
                                .cornerRadius(9)
                                .annotation(position: .top) {
                                    if item.count > 0 {
                                        Text("\(item.count)")
                                            .font(.caption2.weight(.bold).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .frame(height: 190)
                            .chartYAxis {
                                AxisMarks(position: .leading)
                            }
                        }
                    }
                    .padding(18)
                    .kargoContentCard(cornerRadius: KargoRayon.primaire)

                    // Classement transporteurs avec monogrammes
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Transporteurs principaux")
                            .font(.headline)

                        if topTransporteurs.isEmpty {
                            Text("Aucune donnée pour l'instant.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 12)
                        } else {
                            let maxCount = Double(topTransporteurs.first?.count ?? 1)
                            ForEach(topTransporteurs) { tr in
                                let couleur = KargoPalette.couleurTransporteur(tr.transporteur.id)
                                HStack(spacing: 12) {
                                    KargoCarrierMonogram(transporteur: tr.transporteur, couleurAccent: couleur, taille: 36)
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text(tr.transporteur.nom)
                                                .font(.subheadline.weight(.semibold))
                                            Spacer()
                                            Text("\(tr.count)")
                                                .font(.subheadline.weight(.bold).monospacedDigit())
                                                .foregroundStyle(couleur)
                                        }
                                        KargoMiniRail(progression: Double(tr.count) / max(maxCount, 1), couleur: couleur)
                                    }
                                }
                            }
                        }
                    }
                    .padding(18)
                    .kargoContentCard(cornerRadius: KargoRayon.primaire)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .kargoMargeBasTabBar()
        }
        .navigationTitle("Statistiques")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func statCard(titre: String, valeur: String, icone: String, couleur: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(KargoPalette.surfaceSubtile)
                    .frame(width: 34, height: 34)
                Image(systemName: icone)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(couleur)
            }
            Text(valeur)
                .font(.system(.title2, design: .rounded, weight: .bold).monospacedDigit())
            Text(titre)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kargoContentCard(cornerRadius: KargoRayon.secondaire)
    }
}
