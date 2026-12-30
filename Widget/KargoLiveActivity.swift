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

    private static func pinVisible(_ code: String?, respecterConfidentialite: Bool = false) -> String? {
        // Le réglage protège l'écran verrouillé, mais ne doit pas supprimer le PIN
        // de la Dynamic Island développée ni de la Smart Stack de la montre.
        if respecterConfidentialite && KargoReglagesPartages.masquerPinVerrouille { return nil }
        guard let c = code?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty else { return nil }
        return c
    }

    private static func icone(pour state: KargoActivityAttributes.ContentState) -> String {
        let s = state.symbole.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? state.statut.symbole : s
    }

    /// La Live Activity reprend l'accent Graphite de l'app, y compris pour
    /// les états créés par une ancienne version avec une palette différente.
    private static func accent(pour state: KargoActivityAttributes.ContentState) -> Color {
        state.statut == .exception ? Color(uiColor: .systemRed) : (state.statut == .delivered ? Color(uiColor: .systemGreen) : Color(uiColor: .systemBlue))
    }

    private static func keyline(pour state: KargoActivityAttributes.ContentState) -> Color {
        accent(pour: state)
    }

    private static func estAccentNeutre(pour state: KargoActivityAttributes.ContentState) -> Bool {
        false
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
            .widgetURL(Self.deepLinkURL(
                colisId: a.colisId,
                pin: KargoReglagesPartages.masquerPinVerrouille ? nil : pin
            ))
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
                    HStack(spacing: 8) {
                        KargoCarrierMark(id: s.transporteurId, nom: s.transporteurNom)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.nom)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .truncationMode(.tail)
                            Text(s.transporteurNom)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.78))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .truncationMode(.tail)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 3) {
                        Image(systemName: "clock")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.72))
                        Text(s.etaTexte.isEmpty ? "En transit" : s.etaTexte)
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.trailing)
                            .minimumScaleFactor(0.72)
                    }
                    .frame(maxWidth: 76, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: "shippingbox")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.82))
                            Text(s.statutLibelle)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.96))
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                            Spacer(minLength: 0)
                            Text(badge)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(neutre ? Color.white : Color.black)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(fondBadge, in: .capsule)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if let mode = s.modeTransportLibelle, !mode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: s.modeTransportSymbole ?? "shippingbox")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.82))
                                Text(mode)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .truncationMode(.tail)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if !s.lieuActuel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "mappin")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.82))
                                Text(s.lieuActuel)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.86))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                                    .truncationMode(.tail)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let code = pin {
                            HStack(spacing: 6) {
                                Image(systemName: "key.horizontal.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Code de retrait")
                                    .font(.system(size: 11, weight: .medium))
                                Spacer(minLength: 4)
                                Text(code)
                                    .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                                    .tracking(1)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let destination = s.modeRetraitLibelle, !destination.isEmpty {
                            Text(KargoLiveActivityFormatter.modeRetraitCourt(destination) ?? destination)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        KargoLiveProgressBar(progression: prog, accent: accent)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 5)
                }
            } compactLeading: {
                KargoIslandLeading(transporteurId: s.transporteurId, transporteurNom: s.transporteurNom)
            } compactTrailing: {
                KargoIslandTrailing(eta: s.etaTexte, accent: accent, estLivraisonAujourdhui: s.estLivraisonAujourdhui || s.statut == .outForDelivery)
            } minimal: {
                KargoCarrierMark(id: s.transporteurId, nom: s.transporteurNom, compact: true)
            }
            .widgetURL(Self.deepLinkURL(colisId: a.colisId, pin: pin))
            .keylineTint(Self.keyline(pour: s))
            .contentMargins(.all, 8, for: .expanded)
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
        // Le fond reste translucide : ne jamais poser une icône sur une tuile de même couleur.
        accent.opacity(0.16)
    }

    private var pinEcranVerrouille: String? {
        KargoReglagesPartages.masquerPinVerrouille ? nil : pin
    }

    private var ligneCodeRetrait: some View {
        Group {
            if let pin = pinEcranVerrouille {
                HStack(spacing: 6) {
                    Image(systemName: "key.horizontal.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(accent)
                    Text("Code de retrait")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.78))
                    Spacer(minLength: 4)
                    Text(pin)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .tracking(0.9)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.42), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
            }
        }
    }

    var body: some View {
        if activityFamily == .small {
            KargoWatchLiveView(
                state: state,
                pct: pct,
                prog: prog,
                icone: icone,
                accent: accent,
                numeroSuivi: numeroSuivi,
                pin: pin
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
                    .allowsHitTesting(false)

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
                        .foregroundStyle(estNeutre ? Color.white : Color.black)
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
                            KargoCarrierMark(id: state.transporteurId, nom: state.transporteurNom)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(state.nom)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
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

                            Text(state.etaTexte.isEmpty ? "En transit" : state.etaTexte)
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.92)).lineLimit(1).minimumScaleFactor(0.75)
                        }

                        ligneCodeRetrait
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
                    KargoCarrierMark(id: state.transporteurId, nom: state.transporteurNom)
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
                        .foregroundStyle(estNeutre ? Color.white : Color.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(fondBadge, in: .capsule)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .truncationMode(.tail)
                        .frame(maxWidth: 132, alignment: .trailing)
                }

                ligneCodeRetrait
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
                    Text(state.etaTexte.isEmpty ? state.statutLibelle : state.etaTexte)
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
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
    let pct: Int
    let prog: Double
    let icone: String
    let accent: Color
    let numeroSuivi: String
    let pin: String?

    private var informationSecondaire: String {
        let eta = state.etaTexte.trimmingCharacters(in: .whitespacesAndNewlines)
        if !eta.isEmpty { return KargoLiveActivityFormatter.bornerLabel(eta, max: 22) }
        let lieu = state.lieuActuel.trimmingCharacters(in: .whitespacesAndNewlines)
        return KargoLiveActivityFormatter.bornerLabel(lieu.isEmpty ? numeroSuivi : lieu, max: 22)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                KargoCarrierMark(id: state.transporteurId, nom: state.transporteurNom, compact: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.nom)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Text(state.transporteurNom)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                Text(state.etaTexte.isEmpty ? "Suivi actif" : KargoLiveActivityFormatter.bornerLabel(state.etaTexte, max: 12))
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.75)
            }

            HStack(spacing: 6) {
                Text(state.statutLibelle)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Spacer(minLength: 4)
                Text(informationSecondaire)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .frame(maxWidth: 86, alignment: .trailing)
            }

            if let pin {
                HStack(spacing: 5) {
                    Image(systemName: "key.horizontal.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(accent)
                    Text("Code de retrait")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text(pin)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .tracking(0.8)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }

            KargoLiveProgressBar(progression: prog, accent: accent)
        }
        // La famille Smart Stack small fait environ 81 pt de haut sur Apple Watch Ultra.
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.clear, for: .widget)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Suivi de \(state.nom), \(state.statutLibelle), \(pct) pour cent")
    }
}

private struct KargoCarrierMark: View {
    let id: String?
    let nom: String
    var compact: Bool = false
    private var marque: String {
        switch (id ?? "").lowercased() {
        case "colissimo": return "colissimo"
        case "laposte", "pickup": return "LA POSTE"
        case "chronopost", "shop2shop": return "Chronopost"
        case "mondialrelay": return "MONDIAL RELAY"
        case "relaiscolis": return "relais colis"
        case "dpd": return "dpd"
        case "gls": return "GLS"
        case "ups": return "UPS"
        case "fedex": return "FedEx"
        case "dhl_express", "dhl_paket", "dhl_ecommerce": return "DHL"
        case "inpost": return "inpost"
        case "amazon": return "amazon"
        case "vintedgo": return "Vinted Go"
        case "cainiao": return "Cainiao"
        default: return KargoLiveActivityFormatter.bornerLabel(nom, max: 12)
        }
    }

    private var initialesCompactes: String {
        switch (id ?? "").lowercased() {
        case "colissimo": return "C"
        case "laposte", "pickup": return "LP"
        case "chronopost", "shop2shop": return "CH"
        case "mondialrelay": return "MR"
        case "relaiscolis": return "RC"
        case "dpd": return "D"
        case "gls": return "G"
        case "ups": return "U"
        case "fedex": return "F"
        case "dhl_express", "dhl_paket", "dhl_ecommerce": return "DHL"
        case "inpost": return "I"
        case "amazon": return "A"
        case "vintedgo": return "VG"
        case "cainiao": return "CN"
        default:
            return String(KargoLiveActivityFormatter.bornerLabel(nom, max: 2).prefix(2)).uppercased()
        }
    }

    var body: some View {
        Group {
            if compact {
                Text(initialesCompactes)
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.15), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
            } else {
                Text(marque)
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(-0.25)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(Color.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            }
        }
        .accessibilityLabel(nom)
    }
}
private struct KargoIslandLeading: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var widthLimitee
    let transporteurId: String?
    let transporteurNom: String

    var body: some View {
        // En largeur réduite (plusieurs Live Activities sur iPhone 18 Pro),
        // un monogramme circulaire évite tout débordement.
        KargoCarrierMark(id: transporteurId, nom: transporteurNom, compact: true)
            .frame(width: widthLimitee ? 28 : 30, height: widthLimitee ? 28 : 30)
    }
}

private struct KargoIslandTrailing: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var widthLimitee
    let eta: String
    let accent: Color
    let estLivraisonAujourdhui: Bool

    private var etaCourte: String {
        let value = eta.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? (estLivraisonAujourdhui ? "Aujourd’hui" : "En transit") : KargoLiveActivityFormatter.bornerLabel(value, max: 10)
    }

    @ViewBuilder
    var body: some View {
        if widthLimitee {
            // Apple recommande de laisser la vue trailing vide quand la largeur
            // est trop faible : le système masque alors cet élément sans couper le texte.
            EmptyView()
        } else {
            HStack(spacing: 4) {
                if estLivraisonAujourdhui { Circle().fill(accent).frame(width: 5, height: 5) }
                Text(etaCourte)
                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.trailing, 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Heure estimée : \(etaCourte)")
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
