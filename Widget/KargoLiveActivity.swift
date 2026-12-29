import WidgetKit
import SwiftUI
import ActivityKit
import UIKit

struct KargoLiveActivity: Widget {
    private static func safeProgress(_ value: Double) -> Double {
        guard value.isFinite else { return 0.06 }
        return min(max(value, 0.0), 1.0)
    }

    private static func safePercent(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int((min(max(value, 0.0), 1.0) * 100.0).rounded())
    }

    private static func pinVisible(_ code: String?) -> String? {
        guard !KargoReglagesPartages.masquerPinVerrouille else { return nil }
        guard let c = code?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty else { return nil }
        return c
    }

    private static func icone(pour state: KargoActivityAttributes.ContentState) -> String {
        let s = state.symbole.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? state.statut.symbole : s
    }

    private static func accent(pour state: KargoActivityAttributes.ContentState) -> Color {
        switch state.statut {
        case .exception: return Color(uiColor: .systemRed)
        case .outForDelivery, .delivered: return Color(uiColor: .systemGreen)
        default:
            return state.estLivraisonAujourdhui ? Color(uiColor: .systemGreen) : Color(uiColor: .systemBlue)
        }
    }

    private static func keyline(pour state: KargoActivityAttributes.ContentState) -> Color {
        switch state.statut {
        case .exception: return Color(uiColor: .systemRed)
        case .outForDelivery, .delivered: return Color(uiColor: .systemGreen)
        default:
            return state.estLivraisonAujourdhui ? Color(uiColor: .systemGreen) : Color(uiColor: .systemBlue).opacity(0.42)
        }
    }

    private static func estAccentNeutre(pour state: KargoActivityAttributes.ContentState) -> Bool {
        state.statut != .exception && state.statut != .outForDelivery && state.statut != .delivered && !state.estLivraisonAujourdhui
    }

    private static func badgeCourt(pour state: KargoActivityAttributes.ContentState, pin: String?, pct: Int) -> String {
        KargoLiveActivityFormatter.badgeCourt(pour: state, pin: pin, pct: pct)
    }

    private static func deepLinkURL(colisId: String, pin: String?) -> URL? {
        if pin != nil {
            return URL(string: "kargo://guichet/\(colisId)")
        }
        return URL(string: "kargo://colis/\(colisId)")
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KargoActivityAttributes.self) { context in
            let a = context.attributes
            let s = context.state
            let pin = Self.pinVisible(s.codeRetrait)
            let prog = Self.safeProgress(s.progression)
            let pct = Self.safePercent(s.progression)
            let icone = Self.icone(pour: s)
            let accent = Self.accent(pour: s)
            let neutre = Self.estAccentNeutre(pour: s)
            let badge = Self.badgeCourt(pour: s, pin: pin, pct: pct)
            let carteImage = KargoLiveActivityMapStore.chargerImage(nomFichier: s.carteFichier)

            KargoLockScreenLiveView(
                colisId: a.colisId,
                numeroSuivi: a.numeroSuivi,
                state: s,
                pin: pin,
                prog: prog,
                pct: pct,
                icone: icone,
                accent: accent,
                estNeutre: neutre,
                badge: badge,
                carteImage: carteImage
            )
            .widgetURL(Self.deepLinkURL(colisId: a.colisId, pin: pin))
            .activityBackgroundTint(Color(uiColor: .secondarySystemGroupedBackground))
            .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let a = context.attributes
            let s = context.state
            let pin = Self.pinVisible(s.codeRetrait)
            let prog = Self.safeProgress(s.progression)
            let pct = Self.safePercent(s.progression)
            let icone = Self.icone(pour: s)
            let accent = Self.accent(pour: s)
            let neutre = Self.estAccentNeutre(pour: s)
            let badge = Self.badgeCourt(pour: s, pin: pin, pct: pct)
            let fondBadge: Color = neutre ? Color.white.opacity(0.18) : accent.opacity(0.92)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 7) {
                        Image(systemName: icone)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(neutre ? .white : accent)
                            .frame(width: 27, height: 27)
                            .background(neutre ? Color.white.opacity(0.13) : accent.opacity(0.20), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.nom)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.62)
                                .truncationMode(.tail)
                            Text(s.transporteurNom)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                                .minimumScaleFactor(0.62)
                                .truncationMode(.tail)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dynamicIsland(verticalPlacement: .belowIfTooWide)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(badge)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(fondBadge, in: .capsule)
                            .lineLimit(1)
                            .minimumScaleFactor(0.58)
                            .truncationMode(.tail)
                        Text("\(pct)%")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.68))
                    }
                    .frame(maxWidth: 82, alignment: .trailing)
                    .dynamicIsland(verticalPlacement: .belowIfTooWide)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: "shippingbox")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.68))
                            Text(s.statutLibelle)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.90))
                                .lineLimit(1)
                                .minimumScaleFactor(0.68)
                            Spacer(minLength: 4)
                            if !s.etaTexte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(s.etaTexte)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.62)
                                    .frame(maxWidth: 112, alignment: .trailing)
                            }
                        }
                        if let mode = s.modeTransportLibelle, !mode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: s.modeTransportSymbole ?? "shippingbox")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.72))
                                Text("Transport : \\(mode)")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.88))
                                    .lineLimit(1)
                            }
                        }
                        if !s.lieuActuel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: "mappin")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.62))
                                Text(s.lieuActuel)
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.72))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.62)
                                    .truncationMode(.tail)
                            }
                        }
                        KargoLiveProgressBar(progression: prog, accent: accent)
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                KargoIslandLeading(icone: icone, accent: accent, neutre: neutre)
            } compactTrailing: {
                KargoIslandTrailing(
                    pct: pct,
                    accent: accent,
                    estLivraisonAujourdhui: s.estLivraisonAujourdhui || s.statut == .outForDelivery
                )
            } minimal: {
                Gauge(value: max(prog, 0.08)) {
                    Image(systemName: icone)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(neutre ? Color.white : accent)
            }
            .widgetURL(Self.deepLinkURL(colisId: a.colisId, pin: pin))
            .keylineTint(Self.keyline(pour: s))
        }
        // .small = Smart Stack Apple Watch ; .medium = écran verrouillé iPhone/iPad et StandBy.
        .supplementalActivityFamilies([.small, .medium])
    }
}

// MARK: - Écran verrouillé (iPhone 18 Pro Max & iOS 27.3.1 Liquid Glass)

private struct KargoLockScreenLiveView: View {
    @Environment(\.activityFamily) private var activityFamily
    let colisId: String
    let numeroSuivi: String
    let state: KargoActivityAttributes.ContentState
    let pin: String?
    let prog: Double
    let pct: Int
    let icone: String
    let accent: Color
    let estNeutre: Bool
    let badge: String
    let carteImage: UIImage?

    private var hauteurCarte: CGFloat {
        switch activityFamily {
        case .medium: return 150
        case .small: return 96
        @unknown default: return 144
        }
    }

    private var fondBadge: Color {
        estNeutre ? Color.black.opacity(0.62) : accent.opacity(0.92)
    }

    private var fondIcone: Color {
        estNeutre ? accent.opacity(0.16) : accent
    }

    var body: some View {
        if activityFamily == .small {
            KargoWatchLiveView(
                state: state,
                badge: badge,
                pct: pct,
                prog: prog,
                icone: icone,
                accent: accent,
                numeroSuivi: numeroSuivi
            )
        } else if let carteImage {
            ZStack(alignment: .bottom) {
                // 1. Vraie carte MapKit bord à bord
                Image(uiImage: carteImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .frame(height: hauteurCarte)
                    .clipped()

                // 2. Fondu dégradé doux multi-stops (style Hero Apple TV)
                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.18), location: 0.0),
                        .init(color: Color.black.opacity(0.08), location: 0.28),
                        .init(color: Color.black.opacity(0.68), location: 0.62),
                        .init(color: Color.black.opacity(0.94), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // 3. Superposition sobre : badge haut droit + bandeau bas
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        HStack(spacing: 5) {
                            Image(systemName: state.estLivraisonAujourdhui ? "calendar.badge.clock" : icone)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.95))
                            Text(state.estLivraisonAujourdhui ? "Aujourd’hui" : state.statutLibelle)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.95))
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .truncationMode(.tail)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.58), in: .capsule)
                        .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.5))
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Spacer(minLength: 4)

                        HStack(spacing: 5) {
                            if pin != nil {
                                Image(systemName: "lock.open.fill")
                                    .font(.system(size: 9, weight: .bold))
                            } else {
                                Image(systemName: "clock")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            Text(badge)
                                .font(.system(size: 10, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .truncationMode(.tail)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(fondBadge, in: .capsule)
                        .overlay(Capsule().strokeBorder(.white.opacity(estNeutre ? 0.20 : 0.0), lineWidth: 0.5))
                        .frame(maxWidth: 116, alignment: .trailing)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: icone)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(fondIcone, in: .rect(cornerRadius: 9, style: .continuous))

                            VStack(alignment: .leading, spacing: 1) {
                                Text(state.nom)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                HStack(spacing: 5) {
                                    Text(state.transporteurNom)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.white.opacity(0.76))
                                    Text("·")
                                        .foregroundStyle(.white.opacity(0.45))
                                    Text(state.lieuActuel.isEmpty ? numeroSuivi : state.lieuActuel)
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.76))
                                        .lineLimit(1)
                                }
                            }

                            Spacer(minLength: 6)

                            Text("\(pct) %")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.92))
                        }

                        KargoLiveProgressBar(progression: prog, accent: accent)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: .infinity)
            .frame(height: hauteurCarte)
        } else {
            // Repli architectural sobre si aucune coordonnée GPS n'est encore connue
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: icone)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(accent)
                        .frame(width: 36, height: 36)
                        .background(fondIcone, in: .rect(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.nom)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("\(state.transporteurNom) · \(state.statutLibelle)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text(badge)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(fondBadge, in: .capsule)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .truncationMode(.tail)
                        .frame(maxWidth: 132, alignment: .trailing)
                }

                KargoLiveProgressBar(progression: prog, accent: accent)

                HStack {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.caption2)
                        .foregroundStyle(accent)
                    Text(state.lieuActuel.isEmpty ? numeroSuivi : state.lieuActuel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(pct) %")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
        }
    }
}

/// Présentation dédiée à la Smart Stack : carte en premier, puis statut et progression.
/// Apple recommande une mise en page watchOS spécifique plutôt que de réutiliser
/// les deux régions compactes de la Dynamic Island.
private struct KargoWatchLiveView: View {
    let state: KargoActivityAttributes.ContentState
    let badge: String
    let pct: Int
    let prog: Double
    let icone: String
    let accent: Color
    let numeroSuivi: String

    private var lieu: String {
        let value = state.lieuActuel.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? numeroSuivi : value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icone)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: 24, height: 24)
                    .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.nom)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(state.transporteurNom)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                Spacer(minLength: 3)
                Text("\(pct)%")
                    .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(accent)
            }

            HStack(spacing: 6) {
                Image(systemName: "location.fill")
                    .foregroundStyle(accent)
                Text(lieu)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .font(.system(size: 9, weight: .medium))
            .frame(maxWidth: .infinity, alignment: .leading)

            if !state.etaTexte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Label(state.etaTexte, systemImage: "clock")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(accent)
                    .lineLimit(1)
            }

            HStack(spacing: 7) {
                KargoLiveProgressBar(progression: prog, accent: accent)
                Text(badge)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.regularMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(accent.opacity(0.22), lineWidth: 1)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct KargoIslandLeading: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var widthLimitee
    let icone: String
    let accent: Color
    let neutre: Bool

    var body: some View {
        Image(systemName: icone)
            .font(.system(size: widthLimitee ? 11 : 12, weight: .semibold))
            .foregroundStyle(neutre ? .white : accent)
            .padding(.leading, 2)
    }
}

private struct KargoIslandTrailing: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var widthLimitee
    let pct: Int
    let accent: Color
    let estLivraisonAujourdhui: Bool

    var body: some View {
        HStack(spacing: widthLimitee ? 2 : 4) {
            if estLivraisonAujourdhui && !widthLimitee {
                Circle()
                    .fill(accent)
                    .frame(width: 5, height: 5)
            }
            Text("\(pct)%")
                .font(.system(size: widthLimitee ? 10 : 11, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.trailing, 2)
    }
}

private struct KargoLiveProgressBar: View {
    let progression: Double
    let accent: Color

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let p = min(max(progression, 0.06), 1.0)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                    .frame(height: 4)
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [accent.opacity(0.55), accent],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(10, w * p), height: 4)
            }
        }
        .frame(height: 4)
    }
}
