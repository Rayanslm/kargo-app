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
    let nom: String
    let count: Int
}

struct StatsView: View {
    @Environment(KargoStore.self) private var store

    private var tousColis: [Colis] {
        store.colis
    }

    private var nbLivres: Int {
        tousColis.filter { $0.statut == .delivered }.count
    }

    private var nbActifs: Int {
        store.colisActifs.count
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
            .map { TransporteurStat(id: $0.key, nom: Transporteur.trouver($0.key).nom, count: $0.value) }
            .sorted { $0.count > $1.count }
            .prefix(6)
            .map { $0 }
    }

    var body: some View {
        ZStack {
            KargoGlassBackground()

            ScrollView {
                VStack(spacing: 16) {
                    // KPIs principaux
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        statCard(titre: "Total colis", valeur: "\(tousColis.count)", icone: "shippingbox.fill", couleur: Color.accentColor)
                        statCard(titre: "Livrés", valeur: "\(nbLivres)", icone: "checkmark.seal.fill", couleur: KargoPalette.emeraude)
                        statCard(titre: "En cours", valeur: "\(nbActifs)", icone: "box.truck.fill", couleur: KargoPalette.ambre)
                        statCard(
                            titre: "Délai moyen",
                            valeur: delaiMoyenJours.map { String(format: "%.1f j", $0) } ?? "—",
                            icone: "clock.fill",
                            couleur: KargoPalette.cyan
                        )
                    }

                    // Graphique mensuel
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Colis ajoutés par mois")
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
                                .foregroundStyle(Color.accentColor.gradient)
                                .cornerRadius(8)
                                .annotation(position: .top) {
                                    if item.count > 0 {
                                        Text("\(item.count)")
                                            .font(.caption2.weight(.semibold).monospacedDigit())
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
                    .kargoGlassCard(cornerRadius: KargoRayon.primaire)

                    // Classement transporteurs
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Transporteurs les plus utilisés")
                            .font(.headline)

                        if topTransporteurs.isEmpty {
                            Text("Aucune donnée pour l'instant.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 12)
                        } else {
                            let maxCount = Double(topTransporteurs.first?.count ?? 1)
                            ForEach(Array(topTransporteurs.enumerated()), id: \.element.id) { idx, tr in
                                VStack(spacing: 6) {
                                    HStack {
                                        Text("\(idx + 1).")
                                            .font(.caption.weight(.bold).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .frame(width: 20, alignment: .leading)
                                        Text(tr.nom)
                                            .font(.subheadline.weight(.medium))
                                        Spacer()
                                        Text("\(tr.count)")
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(Color.accentColor)
                                    }
                                    ProgressView(value: Double(tr.count), total: max(maxCount, 1))
                                        .tint(Color.accentColor)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                    .padding(18)
                    .kargoGlassCard(cornerRadius: KargoRayon.primaire)
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
        }
        .navigationTitle("Statistiques")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func statCard(titre: String, valeur: String, icone: String, couleur: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icone)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(couleur)
                Spacer()
            }
            Text(valeur)
                .font(.title2.weight(.semibold).monospacedDigit())
            Text(titre)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kargoGlassCard(cornerRadius: KargoRayon.primaire)
    }
}
