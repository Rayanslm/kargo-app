import SwiftUI

/// Bandeau d'accueil : estimation automatique du prochain colis actif.
struct PredictionAccueilBanner: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let colisSelectionne: Colis?
    let compacte: Bool
    @State private var prediction: PredictionIA?
    @State private var chargement = false

    init(colisSelectionne: Colis?, compacte: Bool = false) {
        self.colisSelectionne = colisSelectionne
        self.compacte = compacte
    }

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
                contenu(colis)
                    .task(id: "\(colis.id.uuidString)|\(PredictionIACache.signature(colis))") {
                        await calculer(colis)
                    }
                    .id(colis.id)
            }
        }
    }

    private func calculer(_ colis: Colis) async {
        await calculer(colis, forcer: false)
    }

    private func calculer(_ colis: Colis, forcer: Bool) async {
        prediction = nil
        guard !Task.isCancelled else { return }
        if !forcer, let cache = PredictionIACache.charger(pour: colis) {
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

    private func lieuCompact(_ colis: Colis) -> String? {
        let lieu = colis.lieuExactAffiche.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lieu.isEmpty else { return nil }
        return lieu.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? lieu
    }

    @ViewBuilder
    private func contenu(_ colis: Colis) -> some View {
        if compacte {
            contenuCompact(colis)
        } else {
            contenuComplet(colis)
        }
    }

    private func contenuComplet(_ colis: Colis) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(KargoPalette.graphite)
                .frame(width: 26, height: 32)

            VStack(alignment: .leading, spacing: 3) {
                Text("ESTIMATION DE LIVRAISON")
                    .font(.caption2.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(KargoPalette.graphite)
                    .lineLimit(1)

                if let prediction {
                    Text(dateAffichee(prediction))
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(KargoPalette.encre)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 5) {
                        Text(colis.transporteur.nom)
                        Text("·")
                        Text("\(prediction.confiance) % de confiance")
                    }
                    .font(.caption)
                    .foregroundStyle(KargoPalette.graphite)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                    if let lieu = lieuCompact(colis) {
                        Label("Dernier scan · \(lieu)", systemImage: "shippingbox")
                            .font(.caption2)
                            .foregroundStyle(KargoPalette.graphite)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(chargement ? "Analyse de votre livraison…" : "Estimation en préparation")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KargoPalette.encre)
                    Text("Analyse automatique du suivi et des délais transporteur")
                        .font(.caption2)
                        .foregroundStyle(KargoPalette.graphite)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)

            if chargement && prediction == nil {
                ProgressView().tint(KargoPalette.graphite).controlSize(.small)
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(libelleAccessibilite(colis))
        .accessibilityIdentifier("hero-prediction-inline")
    }

    private func contenuCompact(_ colis: Colis) -> some View {
        HStack(alignment: .center, spacing: 7) {
            Image(systemName: "sparkles")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(KargoPalette.graphite)
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                if let prediction {
                    Text("ETA \(dateAffichee(prediction)) · \(prediction.confiance) %")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KargoPalette.encre)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .minimumScaleFactor(0.78)
                        .fixedSize(horizontal: false, vertical: true)

                    if let lieu = lieuCompact(colis) {
                        Text("Dernier scan · \(lieu)")
                            .font(.caption2)
                            .foregroundStyle(KargoPalette.graphite)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                            .minimumScaleFactor(0.82)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(chargement ? "Analyse de la livraison…" : "Estimation en préparation")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KargoPalette.encre)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(libelleAccessibilite(colis))
            .accessibilityIdentifier("hero-prediction-inline")

            Button {
                Task { await calculer(colis, forcer: true) }
            } label: {
                Group {
                    if chargement {
                        ProgressView().controlSize(.small).tint(KargoPalette.graphite)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KargoPalette.graphite)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(chargement)
            .accessibilityLabel("Actualiser l’estimation de \(colis.nom)")
            .accessibilityIdentifier("hero-prediction-refresh")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func libelleAccessibilite(_ colis: Colis) -> String {
        var elements = ["Estimation de livraison pour \(colis.nom)"]
        if let prediction {
            elements.append(dateAffichee(prediction))
            elements.append("confiance \(prediction.confiance) pour cent")
            if let lieu = lieuCompact(colis) { elements.append("dernier scan à \(lieu)") }
        } else {
            elements.append(chargement ? "calcul en cours" : "estimation en préparation")
        }
        return elements.joined(separator: ", ")
    }

    private func dateAffichee(_ prediction: PredictionIA) -> String {
        if let date = prediction.dateISO {
            let texte = date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide).day().month(.wide))
            return texte.prefix(1).uppercased() + texte.dropFirst()
        }
        return prediction.dateEstimeeIA
    }
}
