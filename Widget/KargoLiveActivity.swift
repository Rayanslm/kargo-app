import WidgetKit
import SwiftUI
import ActivityKit
import UIKit

enum KargoPalette {
    static let noir = Color.black
}

private struct KargoIslandCarrierLogo: View {
    let transporteurId: String?
    let transporteurNom: String
    let taille: CGFloat

    private var assetName: String? {
        switch (transporteurId ?? "").lowercased().filter { $0.isLetter || $0.isNumber } {
        case "colissimo": "KargoCarrierColissimo"
        case "laposte", "pickup": "KargoCarrierLaPoste"
        case "chronopost", "shop2shop": "KargoCarrierChronopost"
        case "mondialrelay": "KargoCarrierMondialRelay"
        case "relaiscolis": "KargoCarrierRelaisColis"
        case "dpd": "KargoCarrierDPD"
        case "gls": "KargoCarrierGLS"
        case "ups": "KargoCarrierUPS"
        case "fedex": "KargoCarrierFedEx"
        case "dhl", "dhlexpress", "dhlpaket", "dhlecommerce": "KargoCarrierDHL"
        case "inpost": "KargoCarrierInPost"
        case "amazon", "swiship": "KargoCarrierAmazon"
        case "vintedgo": "KargoCarrierVintedGo"
        case "cainiao": "KargoCarrierCainiao"
        case "colisprive": "KargoCarrierColisPrive"
        case "postnl": "KargoCarrierPostNL"
        case "bpost": "KargoCarrierBPost"
        case "royalmail": "KargoCarrierRoyalMail"
        case "usps": "KargoCarrierUSPS"
        default: nil
        }
    }

    var body: some View {
        Group {
            if let assetName {
                Image(assetName)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "shippingbox.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white)
            }
        }
        .frame(width: taille, height: taille)
        .clipped()
        .accessibilityLabel(transporteurNom)
    }
}

struct KargoLiveActivity: Widget {
    private static func safeProgress(_ value: Double) -> Double {
        guard value.isFinite else { return 0.06 }
        return min(max(value, 0.0), 1.0)
    }

    private static func safePercent(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int((min(max(value, 0.0), 1.0) * 100.0).rounded())
    }

    private static func pinVisible(_ code: String?, hidden: Bool) -> String? {
        if hidden { return nil }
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
            let pin = Self.pinVisible(s.codeRetrait, hidden: s.hidePinOnLockScreen)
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
            // Le réglage de confidentialité concerne uniquement l’écran verrouillé.
            // La Dynamic Island reste le point d’accès rapide au code de retrait.
            let prog = Self.safeProgress(s.progression)
            let pct = Self.safePercent(s.progression)
            let accent = Self.accent(pour: s)
            let modeCourt = KargoLiveActivityFormatter.modeRetraitCourt(s.modeRetraitLibelle)
            let lieuCourt = s.lieuActuel.trimmingCharacters(in: .whitespacesAndNewlines)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    KargoIslandLeading(transporteurId: s.transporteurId, transporteurNom: s.transporteurNom, expanded: true)
                    
                }
                DynamicIslandExpandedRegion(.trailing) {
                    KargoIslandExpandedTrailing(
                        libelle: modeCourt ?? KargoLiveActivityFormatter.bornerLabel(s.statutLibelle, max: 12),
                        accent: accent,
                        estLivraisonAujourdhui: s.estLivraisonAujourdhui || s.statut == .outForDelivery
                    )
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.nom)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        Text(s.statutLibelle)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        if modeCourt != nil || !lieuCourt.isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: modeCourt != nil ? (s.modeTransportSymbole ?? "shippingbox") : "mappin")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.82))
                                Text([modeCourt, lieuCourt.isEmpty ? nil : lieuCourt].compactMap { $0 }.joined(separator: " · "))
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.88))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }

                        if let code = Self.pinVisible(s.codeRetrait, hidden: false) {
                            HStack(spacing: 6) {
                                Image(systemName: "key.horizontal.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.9))
                                Text("Code de retrait")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.82))
                                Spacer(minLength: 4)
                                Text(code)
                                    .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                                    .tracking(0.7)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        KargoDeliveryMotion(progression: prog, accent: accent)
                            .padding(.horizontal, 7)
                            .padding(.bottom, 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 1)
                    .padding(.horizontal, 1)
                    .padding(.bottom, 2)
                }
            } compactLeading: {
                KargoIslandLeading(transporteurId: s.transporteurId, transporteurNom: s.transporteurNom)
                    .frame(width: 20, height: 20)
                    .fixedSize()
            } compactTrailing: {
                Text(s.isReadyForPickup ? "PIN" : "OK")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            } minimal: {
                KargoIslandCarrierLogo(transporteurId: s.transporteurId, transporteurNom: s.transporteurNom, taille: 18)
                    .frame(width: 18, height: 18)
                    .fixedSize()
            }
            .widgetURL(Self.deepLinkURL(colisId: a.colisId, pin: Self.pinVisible(s.codeRetrait, hidden: false)))
            .keylineTint(.clear)
            .contentMargins(.all, 10, for: .expanded)
            .contentMargins(.all, 7, for: .compactLeading)
            .contentMargins(.all, 7, for: .compactTrailing)
            .contentMargins(.all, 5, for: .minimal)
        }
        // .small = Smart Stack Apple Watch ; .medium = écran verrouillé iPhone/iPad et StandBy.
        .supplementalActivityFamilies([.small, .medium])
        .contentMarginsDisabled()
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
        estNeutre ? KargoPalette.noir.opacity(0.62) : accent.opacity(0.92)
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
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Code de retrait").font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.78))
                        if let deadline = state.pickupDeadline, !deadline.isEmpty {
                            Text("Avant le \(deadline)").font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.62))
                        }
                    }
                    Spacer(minLength: 4)
                    Text(pin)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .tracking(0.9)
                        .foregroundStyle(.white)
                        .frame(maxWidth: 108, alignment: .trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(KargoPalette.noir.opacity(0.42), in: Capsule())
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
                        .init(color: KargoPalette.noir.opacity(0.34), location: 0.0),
                        .init(color: KargoPalette.noir.opacity(0.52), location: 0.34),
                        .init(color: KargoPalette.noir.opacity(0.78), location: 0.70),
                        .init(color: KargoPalette.noir.opacity(0.96), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                // 3. Superposition sobre : badge haut droit + bandeau bas
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        HStack(spacing: 5) {
                            Image(systemName: state.estLivraisonAujourdhui ? "calendar.badge.clock" : icone)
                                .font(.caption.weight(.semibold)).imageScale(.small).frame(width: 13, height: 13)
                                .foregroundStyle(.white.opacity(0.95))
                            Text(state.estLivraisonAujourdhui ? "Aujourd’hui" : state.statutLibelle)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.95))
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .truncationMode(.tail)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(KargoPalette.noir.opacity(0.68), in: .capsule)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Spacer(minLength: 3)

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(state.nom)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.76)
                                Text([
                                    state.transporteurNom,
                                    KargoLiveActivityFormatter.modeRetraitCourt(state.modeRetraitLibelle)
                                ].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .layoutPriority(1)

                            Text(state.etaTexte.isEmpty ? "En transit" : state.etaTexte)
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.94))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(maxWidth: 72, alignment: .trailing)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        ligneCodeRetrait
                        KargoDeliveryMotion(progression: prog, accent: accent)
                    }
                }
                .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity)
            .frame(height: hauteurCarte)
            .clipped()
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            // Repli architectural sobre si aucune coordonnée GPS n'est encore connue
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    KargoIslandCarrierLogo(transporteurId: state.transporteurId, transporteurNom: state.transporteurNom, taille: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.nom)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        Text("\(state.transporteurNom) · \(state.statutLibelle)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text(badge)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(estNeutre ? Color.white : KargoPalette.noir)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(fondBadge, in: .capsule)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .truncationMode(.tail)
                        .frame(maxWidth: 132, alignment: .trailing)
                }

                ligneCodeRetrait
                KargoDeliveryMotion(progression: prog, accent: accent)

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
        if let mode = KargoLiveActivityFormatter.modeRetraitCourt(state.modeRetraitLibelle) {
            return mode
        }
        let lieu = state.lieuActuel.trimmingCharacters(in: .whitespacesAndNewlines)
        return lieu.isEmpty ? numeroSuivi : lieu
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                KargoIslandCarrierLogo(transporteurId: state.transporteurId, transporteurNom: state.transporteurNom, taille: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.nom)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                    Text(state.transporteurNom)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                Text(state.etaTexte.isEmpty ? "Suivi actif" : state.etaTexte)
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(accent).lineLimit(1).minimumScaleFactor(0.58)
            }

            HStack(spacing: 6) {
                Text(state.statutLibelle)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                Spacer(minLength: 4)
                Text(informationSecondaire)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.58)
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

            KargoDeliveryMotion(progression: prog, accent: accent)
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

private typealias KargoCarrierMark = CarrierBadge
private struct KargoIslandLeading: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var widthLimitee
    let transporteurId: String?
    let transporteurNom: String
    var expanded = false

    var body: some View {
        // Le logo étendu garde une marge intérieure pour ne pas toucher l'arrondi système.
        let dimension: CGFloat = expanded ? 30 : 18
        KargoIslandCarrierLogo(
            transporteurId: transporteurId,
            transporteurNom: transporteurNom,
            taille: dimension
        )
        .frame(width: dimension, height: dimension)
        .clipped()
    }
}

private struct KargoIslandTrailing: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var widthLimitee
    let eta: String
    let accent: Color
    let estLivraisonAujourdhui: Bool

    private var etaCourte: String {
        let value = eta.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? (estLivraisonAujourdhui ? "Aujourd’hui" : "En transit") : KargoLiveActivityFormatter.bornerLabel(value, max: 9)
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
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.trailing, 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Heure estimée : \(etaCourte)")
        }
    }
}

private struct KargoIslandExpandedTrailing: View {
    let libelle: String
    let accent: Color
    let estLivraisonAujourdhui: Bool

    var body: some View {
        HStack(spacing: 4) {
            if estLivraisonAujourdhui {
                Circle()
                    .fill(accent)
                    .frame(width: 5, height: 5)
            }
            Text(libelle)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.62)
                .truncationMode(.tail)
                .frame(maxWidth: 76, alignment: .trailing)
        }
        .frame(maxWidth: 80, alignment: .trailing)
        .padding(.trailing, 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(libelle)
    }
}

private struct KargoDeliveryMotion: View {
    let progression: Double
    let accent: Color
    var vehicle = true

    var body: some View {
        GeometryReader { geo in
            let value = progression.isFinite ? min(max(progression, 0), 1) : 0
            let inset: CGFloat = 9
            let travel = max(geo.size.width - inset * 2, 0)
            ZStack {
                Capsule()
                    .fill(.white.opacity(0.16))
                    .frame(height: 1.5)
                    .padding(.horizontal, inset)
                    .offset(y: 4)
                Circle()
                    .fill(.white.opacity(0.68))
                    .frame(width: 3, height: 3)
                    .position(x: geo.size.width - inset, y: geo.size.height / 2 + 4)
                Image(systemName: vehicle ? "car.side.fill" : "shippingbox.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(accent)
                    .shadow(color: accent.opacity(0.45), radius: 5, y: 1)
                    // Le centre du véhicule suit exactement le pourcentage reçu d'ActivityKit.
                    .position(x: inset + travel * value, y: geo.size.height / 2)
                    .animation(.spring(response: 0.55, dampingFraction: 0.82), value: value)
            }
        }
        .frame(height: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progression du colis : \(Int((min(max(progression.isFinite ? progression : 0, 0), 1) * 100).rounded())) pour cent")
    }
}
