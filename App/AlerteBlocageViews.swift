import SwiftUI
import UIKit

/// Ligne d'alerte ambre compacte dans les listes (remplace le sous-titre quand un colis est bloqué).
struct LigneBlocageCarte: View {
    let alerte: AlerteBlocageColis
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: alerte.symbole)
                .font(.caption.weight(.semibold))
                .foregroundStyle(KargoPalette.ambre)
                .accessibilityHidden(true)
            Text(alerte.texteCarte)
                .font(.caption.weight(.medium))
                .foregroundStyle(KargoPalette.ambre)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Contenu natif de la section alerte sur la fiche colis (sans verre empilé sur le contenu).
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
                    Label("Ouvrir le suivi", systemImage: "arrow.up.right.square")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.accentColor)
                .controlSize(.regular)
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
                    Label(numeroCopie ? "Copié" : "Copier le numéro", systemImage: numeroCopie ? "checkmark" : "doc.on.doc")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.accentColor)
                .controlSize(.regular)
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
                    Label(messageCopie ? "Copié" : "Copier un message", systemImage: messageCopie ? "checkmark" : "doc.on.doc")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
