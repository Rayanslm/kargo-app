import SwiftUI

struct TVParcelCardView: View {
    let colis: Colis

    private var blocage: TVTypeBlocage? {
        TVBlocageColis.detecter(pour: colis)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Transporteur
            HStack(spacing: 10) {
                Image(systemName: colis.statut.symbole)
                    .font(.callout)
                    .foregroundStyle(TVPalette.couleurStatut(colis.statut))
                Text(colis.transporteur.nom)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if colis.estDemo {
                    Text("Exemple")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // Nom du colis (2 lignes max)
            Text(colis.nom)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 4)

            // Statut + date prévue
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(TVPalette.couleurStatut(colis.statut))
                        .frame(width: 12, height: 12)
                    Text(colis.statut.libelle)
                        .font(.callout)
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let eta = colis.etaTexte, !eta.isEmpty {
                    Text(eta)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            // Au plus une ligne d'alerte (douane prioritaire sur sans mouvement)
            if let blocage {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: blocage.icone)
                        .font(.callout)
                        .foregroundStyle(TVPalette.ambre)
                    Text(blocage.libelleCarte)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
            } else {
                Text(colis.lieuActuel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, minHeight: 300, maxHeight: 320, alignment: .topLeading)
        .background(TVPalette.surfaceElevated)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        var parts = [colis.nom, colis.transporteur.nom, colis.statut.libelle]
        if let eta = colis.etaTexte, !eta.isEmpty { parts.append(eta) }
        if let blocage { parts.append(blocage.libelleCarte) }
        return parts.joined(separator: ", ")
    }
}
