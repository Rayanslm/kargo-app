import SwiftUI
import CoreLocation

/// Bandeau d'accueil : estimation automatique du prochain colis actif.
struct PredictionAccueilBanner: View {
    @Environment(KargoStore.self) private var store
    @State private var prediction: PredictionIA?
    @State private var chargement = false
    @State private var gestionLocalisation = KargoLocationManager.shared
    @State private var secteurUtilisateur: String?

    private var colisCible: Colis? {
        store.colisActifs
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
                .task(id: PredictionIACache.signature(colis)) {
                    await calculer(colis)
                }
                .onAppear {
                    // Autorisation « Lorsque l’app est active » uniquement ; aucun suivi permanent.
                    gestionLocalisation.demanderEtLocaliser()
                }
                .onChange(of: gestionLocalisation.dernierePosition?.timestamp) { _, _ in
                    Task { await actualiserSecteur() }
                }
            }
        }
    }

    @MainActor
    private func actualiserSecteur() async {
        guard let position = gestionLocalisation.dernierePosition else { return }
        let geocoder = CLGeocoder()
        do {
            let lieux = try await geocoder.reverseGeocodeLocation(position, preferredLocale: Locale(identifier: "fr_FR"))
            guard let placemark = lieux.first else { return }
            secteurUtilisateur = placemark.locality
                ?? placemark.subAdministrativeArea
                ?? placemark.administrativeArea
        } catch {
            // Le bandeau conserve les informations de suivi si le géocodage échoue.
        }
    }

    private func calculer(_ colis: Colis) async {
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
                Text("PROCHAINE LIVRAISON")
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

                    if let secteurUtilisateur {
                        Label("Votre position : \(secteurUtilisateur)", systemImage: "location.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if !colis.lieuExactAffiche.isEmpty {
                        Label("Dernier scan : \(colis.lieuExactAffiche)", systemImage: "location")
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
            return date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide).day().month(.wide))
                .capitalized
        }
        return prediction.dateEstimeeIA
    }
}
