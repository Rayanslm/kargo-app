import WidgetKit
import SwiftUI
import ActivityKit
import UIKit

struct KargoLiveActivity: Widget {
    private static let bleuApple = Color(uiColor: .systemBlue)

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
        case .delivered: return Color(uiColor: .systemGreen)
        default: return bleuApple
        }
    }

    private static func badgeCourt(pour state: KargoActivityAttributes.ContentState, pin: String?, pct: Int) -> String {
        if let pin { return "PIN \(pin)" }
        if let arrets = state.arretsRestants {
            return arrets <= 1 ? "1 arrêt" : "\(arrets) arrêts"
        }
        if !state.etaTexte.isEmpty { return state.etaTexte }
        if let ia = state.etaIA, !ia.isEmpty { return ia }
        if state.estLivraisonAujourdhui { return "Aujourd'hui" }
        return "\(pct) %"
    }

    private static func compactTrailingText(pour state: KargoActivityAttributes.ContentState, pct: Int) -> String {
        if state.statut == .exception { return "Alerte" }
        if let arrets = state.arretsRestants { return "\(arrets) arr." }
        if state.statut == .outForDelivery || state.estLivraisonAujourdhui {
            if state.etaTexte.lowercased().contains("avant") || state.etaTexte.contains("h") {
                let court = state.etaTexte.replacingOccurrences(of: "Avant ", with: "<")
                if court.count <= 7 { return court }
            }
            return "Auj."
        }
        return "\(pct)%"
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
                badge: badge,
                carteImage: carteImage
            )
            .widgetURL(Self.deepLinkURL(colisId: a.colisId, pin: pin))
            .activityBackgroundTint(Color.black.opacity(0.86))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let a = context.attributes
            let s = context.state
            let pin = Self.pinVisible(s.codeRetrait)
            let prog = Self.safeProgress(s.progression)
            let pct = Self.safePercent(s.progression)
            let icone = Self.icone(pour: s)
            let accent = Self.accent(pour: s)
            let badge = Self.badgeCourt(pour: s, pin: pin, pct: pct)
            let trailingCourt = Self.compactTrailingText(pour: s, pct: pct)
            let carteImage = KargoLiveActivityMapStore.chargerImage(nomFichier: s.carteFichier)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(accent.opacity(0.22))
                                .frame(width: 34, height: 34)
                            Image(systemName: icone)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(accent)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.nom)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text("\(s.transporteurNom) · \(s.statutLibelle)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                        }
                    }
                    .padding(.leading, 2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(badge)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.92), in: .capsule)
                            .lineLimit(1)
                        Text("\(pct) %")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.66))
                    }
                    .padding(.trailing, 2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        if let carteImage {
                            ZStack(alignment: .bottomLeading) {
                                Image(uiImage: carteImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 82)
                                    .clipped()

                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.0),
                                        .init(color: Color.black.opacity(0.25), location: 0.45),
                                        .init(color: Color.black.opacity(0.84), location: 1.0),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )

                                HStack(spacing: 6) {
                                    Image(systemName: "mappin.and.ellipse")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(accent)
                                    Text(s.lieuActuel.isEmpty ? a.numeroSuivi : s.lieuActuel)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.white.opacity(0.92))
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if pin != nil {
                                        Text("Guichet ›")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(accent)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.bottom, 7)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
                            )
                        } else {
                            HStack(spacing: 6) {
                                Image(systemName: "mappin.and.ellipse")
                                    .font(.caption2)
                                    .foregroundStyle(accent)
                                Text(s.lieuActuel.isEmpty ? a.numeroSuivi : s.lieuActuel)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.84))
                                    .lineLimit(1)
                                Spacer()
                            }
                        }

                        KargoLiveProgressBar(progression: prog, accent: accent)
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: icone)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                    .padding(.leading, 2)
            } compactTrailing: {
                HStack(spacing: 4) {
                    if s.estLivraisonAujourdhui || s.statut == .outForDelivery {
                        Circle()
                            .fill(accent)
                            .frame(width: 5, height: 5)
                    }
                    Text(trailingCourt)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                .padding(.trailing, 2)
            } minimal: {
                Gauge(value: max(prog, 0.08)) {
                    Image(systemName: icone)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(accent)
            }
            .widgetURL(Self.deepLinkURL(colisId: a.colisId, pin: pin))
            .keylineTint(accent)
        }
    }
}

// MARK: - Écran verrouillé (iPhone 18 Pro Max & iOS 27.3.1 Liquid Glass)

private struct KargoLockScreenLiveView: View {
    let colisId: String
    let numeroSuivi: String
    let state: KargoActivityAttributes.ContentState
    let pin: String?
    let prog: Double
    let pct: Int
    let icone: String
    let accent: Color
    let badge: String
    let carteImage: UIImage?

    var body: some View {
        if let carteImage {
            ZStack(alignment: .bottom) {
                // 1. Vraie carte MapKit bord à bord
                Image(uiImage: carteImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 152)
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
                            Circle()
                                .fill(accent)
                                .frame(width: 6, height: 6)
                            Text(state.estLivraisonAujourdhui ? "LIVRAISON DU JOUR" : state.statutLibelle.uppercased())
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.5)
                                .foregroundStyle(.white.opacity(0.92))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.55), in: .capsule)
                        .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.5))

                        Spacer()

                        HStack(spacing: 4) {
                            if pin != nil {
                                Image(systemName: "lock.open.fill")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.92), in: .capsule)
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: icone)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(accent, in: .rect(cornerRadius: 9, style: .continuous))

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
            .frame(height: 152)
        } else {
            // Repli architectural sobre si aucune coordonnée GPS n'est encore connue
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: icone)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(accent, in: .rect(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.nom)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(state.transporteurNom) · \(state.statutLibelle)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(badge)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.92), in: .capsule)
                        .lineLimit(1)
                }

                KargoLiveProgressBar(progression: prog, accent: accent)

                HStack {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.caption2)
                        .foregroundStyle(accent)
                    Text(state.lieuActuel.isEmpty ? numeroSuivi : state.lieuActuel)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.80))
                        .lineLimit(1)
                    Spacer()
                    Text("\(pct) %")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .padding(14)
        }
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
                    .fill(.white.opacity(0.20))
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
