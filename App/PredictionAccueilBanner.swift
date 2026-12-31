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
        HStack(alignment: .center, spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(KargoPalette.surfaceSubtile)
                Image(systemName: "sparkles")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(KargoPalette.cyan)
            }
            .frame(width: 43, height: 43)

            VStack(alignment: .leading, spacing: 4) {
                Text("ESTIMATION DE LIVRAISON")
                    .font(.caption2.weight(.bold))
                    .tracking(0.75)
                    .foregroundStyle(.secondary)

                if let prediction {
                    Text(dateAffichee(prediction))
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(KargoPalette.encre)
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
                        .foregroundStyle(KargoPalette.encre)
                    Text("Analyse automatique du suivi et des délais transporteur")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)

            if chargement && prediction == nil {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KargoPalette.surfaceSubtile, in: RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: KargoRayon.secondaire, style: .continuous)
                .strokeBorder(KargoPalette.bordureSubtile.opacity(0.8), lineWidth: 0.7)
        }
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
