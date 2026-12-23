import SwiftUI

/// Message transitoire en haut à droite (5 s), non focusable, annoncé par VoiceOver.
struct TVStatusToastView: View {
    let alert: TVStatusAlert

    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: alert.nouveauStatut.symbole)
                .font(.title3)
                .foregroundStyle(TVPalette.couleurStatut(alert.nouveauStatut))

            VStack(alignment: .leading, spacing: 4) {
                Text(alert.titre)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(alert.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(TVPalette.couleurStatut(alert.nouveauStatut).opacity(0.45), lineWidth: 1.5)
        )
        .frame(maxWidth: 620, alignment: .leading)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(alert.titre). \(alert.message)")
    }
}
