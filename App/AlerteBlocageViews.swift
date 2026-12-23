import SwiftUI
import UIKit

/// Indication discrète sur la carte Accueil (remplace la ligne secondaire sous le titre).
struct LigneBlocageCarte: View {
    let alerte: AlerteBlocageColis

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: alerte.symbole)
                .font(.caption.weight(.semibold))
                .foregroundStyle(KargoPalette.ambre)
                .accessibilityHidden(true)
            Text(alerte.texteCarte)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Bandeau d'alerte sur la fiche détail du colis, juste sous la carte statut.
struct BandeauBlocageColis: View {
    let colis: Colis
    let alerte: AlerteBlocageColis
    let onOuvrirSuivi: (URL) -> Void

    @State private var numeroCopie = false
    @State private var messageCopie = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: alerte.symbole)
                    .font(.title3)
                    .foregroundStyle(KargoPalette.ambre)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(alerte.titreBandeau)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(alerte.descriptionBandeau)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let url = colis.urlSuiviTransporteurOfficiel {
                Button {
                    KargoHaptics.impact(.light)
                    onOuvrirSuivi(url)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.right.square")
                            .symbolRenderingMode(.monochrome)
                        Text("Ouvrir le suivi")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
            } else {
                Button {
                    UIPasteboard.general.string = colis.numeroSuivi
                    KargoHaptics.success()
                    numeroCopie = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        numeroCopie = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: numeroCopie ? "checkmark" : "doc.on.doc")
                            .symbolRenderingMode(.monochrome)
                        Text(numeroCopie ? "Copié" : "Copier le numéro")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
            }

            if alerte.motif == .sansMouvement {
                Button {
                    UIPasteboard.general.string = alerte.messageVendeur(numeroSuivi: colis.numeroSuivi)
                    KargoHaptics.success()
                    messageCopie = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        messageCopie = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: messageCopie ? "checkmark" : "doc.on.doc")
                        Text(messageCopie ? "Copié" : "Copier un message")
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(
            .regular.tint(KargoPalette.ambre.opacity(0.14)),
            in: .rect(cornerRadius: 16, style: .continuous)
        )
    }
}
