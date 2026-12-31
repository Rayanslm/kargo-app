import SwiftUI

/// Bandeau d'accueil : estimation automatique du prochain colis actif.
struct PredictionAccueilBanner: View {
    @Environment(KargoStore.self) private var store
    let colisSelectionne: Colis?
    @State private var prediction: PredictionIA?
    @State private var chargement = false

    private var colisCible: Colis? {
        // La sélection du Hero est prioritaire, y compris l'élément d'index 0.
        // L'estimation suit toujours la carte visible, pas un autre colis trié par ETA.
        if let colisSelectionne,
           store.colisActifs.contains(where: { $0.id == colisSelectionne.id }) {
            return colisSelectionne
        }
        return store.colisActifs
            .filter { !$0.estDisponibleRetrait && $0.statutEffectif != .exception }
            .sorted {
                let a = $0.dateLivraisonPourCalendrier ?? .distantFuture
                let b = $1.dateLivraisonPourCalendrier ?? .distantFuture
                if a != b { return a < b }
                return $0.derniereMaj > $1.derniereMaj
            }
            .first
    }

    var body: some View {
        Group {
            if let colis = colisCible {
                Button {
                    store.colisSelectionnePourDetail = colis.id
                } label: {
                    contenu(colis)
                }
                .buttonStyle(.plain)
                .task(id: "\(colis.id.uuidString)|\(PredictionIACache.signature(colis))") {
                    await calculer(colis)
                }
                .id(colis.id)
            }
        }
    }

    private func calculer(_ colis: Colis) async {
        prediction = nil
        guard !Task.isCancelled else { return }
        if let cache = PredictionIACache.charger(pour: colis) {
            prediction = cache
            return
        }
        chargement = true
        defer { chargement = false }
        let resultat = await LocalAIPredictionEngine.predire(colis: colis)
        guard !Task.isCancelled else { return }
        PredictionIACache.enregistrer(resultat, pour: colis)
        prediction = resultat
    }

    private func contenu(_ colis: Colis) -> some View {
        HStack(alignment: .center, spacing: 11) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(KargoPalette.graphite)
                .frame(width: 28, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text("ESTIMATION DE LIVRAISON")
                    .font(.caption2.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)

                if let prediction {
                    Text(dateAffichee(prediction))
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    HStack(spacing: 5) {
                        Text(colis.transporteur.nom)
                        Text("·")
                        Text("\(prediction.confiance) % de confiance")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                    if !colis.lieuExactAffiche.isEmpty {
                        Label("Dernier scan : \(colis.lieuExactAffiche)", systemImage: "shippingbox")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text(chargement ? "Analyse de votre livraison…" : "Estimation en préparation")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Analyse automatique du suivi et des délais transporteur")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)

            if chargement && prediction == nil {
                ProgressView().tint(.white).controlSize(.small)
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KargoPalette.surfaceCalme, in: RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous).strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.8))
        .shadow(color: KargoPalette.noir.opacity(0.06), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Prédiction automatique de livraison")
    }

    private func dateAffichee(_ prediction: PredictionIA) -> String {
        if let date = prediction.dateISO {
            let texte = date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide).day().month(.wide))
            return texte.prefix(1).uppercased() + texte.dropFirst()
        }
        return prediction.dateEstimeeIA
    }
}
