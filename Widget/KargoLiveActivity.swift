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
            // Dans une Live Activity, Image("nom") peut rester silencieusement vide
            // si l’asset n’est pas présent dans le bundle de l’extension. Vérifier
            // réellement sa disponibilité avant de l’afficher.
            if let assetName,
               let logo = UIImage(named: assetName, in: .main, compatibleWith: nil) {
                Image(uiImage: logo)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "shippingbox.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color(uiColor: .systemBlue))
            }
        }
        .padding(3)
        .frame(width: taille, height: taille)
        .background(Color.white.opacity(0.96), in: RoundedRectangle(cornerRadius: max(5, taille * 0.22), style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: max(5, taille * 0.22), style: .continuous)
                .strokeBorder(Color.white.opacity(0.72), lineWidth: 0.7)
        }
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
            let pin = Self.pinVisible(s.codeRetrait, hidden: false)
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
            let prog = Self.safeProgress(s.progression)
            let accent = Self.accent(pour: s)

            return DynamicIsland {
                // Haut gauche : logo transporteur, avec marge pour ne pas toucher le rayon.
                DynamicIslandExpandedRegion(.leading) {
                    KargoIslandCarrierLogo(
                        transporteurId: s.transporteurId,
                        transporteurNom: s.transporteurNom,
                        taille: 24
                    )
                    .padding(.leading, 8)
                    .padding(.top, 4)
                }

                // Haut droite : badge court, jamais tronqué.
                DynamicIslandExpandedRegion(.trailing) {
                    Text(s.isReadyForPickup ? "Prêt" : "Transit")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.58), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
                        .padding(.trailing, 8)
                        .padding(.top, 4)
                }

                // Bas : colis, statut, relais, code et progression réelle.
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.nom)
                                .font(.headline)
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            Text(s.statutLibelle)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.75))
                                .lineLimit(1)
                        }

                        if !s.lieuActuel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "shippingbox")
                                    .font(.caption)
                                    .foregroundStyle(.cyan)
                                Text(s.lieuActuel)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.82))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }

                        if let code = Self.pinVisible(s.codeRetrait, hidden: false), !code.isEmpty {
                            HStack {
                                Label("Code de retrait", systemImage: "key.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.85))
                                Spacer()
                                Text(code)
                                    .font(.system(.caption, design: .monospaced).weight(.bold))
                                    .foregroundStyle(.white)
                                    .monospacedDigit()
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                            }
                        }

                        ProgressView(value: prog)
                            .tint(.blue)
                    }
                    .padding(.horizontal, 6)
                    // La région basse de la Dynamic Island est ancrée au bord :
                    // cette marge remonte le titre et laisse respirer la bulle PIN.
                    .padding(.bottom, 8)
                }
            } compactLeading: {
                KargoIslandCarrierLogo(
                    transporteurId: s.transporteurId,
                    transporteurNom: s.transporteurNom,
                    taille: 20
                )
                .padding(.leading, 2)
            } compactTrailing: {
                Text(s.isReadyForPickup ? "PIN" : "OK")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            } minimal: {
                KargoIslandCarrierLogo(
                    transporteurId: s.transporteurId,
                    transporteurNom: s.transporteurNom,
                    taille: 18
                )
            }
            .widgetURL(Self.deepLinkURL(colisId: a.colisId, pin: Self.pinVisible(s.codeRetrait, hidden: false)))
            .keylineTint(accent)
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
        activityFamily == .medium ? 150 : 96
    }

    private var pinEcranVerrouille: String? {
        // watchOS peut laisser visible le contenu privacySensitive en mode
        // Always-On / poignet baissé. Ne jamais afficher le code dans la Live
        // Activity Watch : il reste consultable dans l'app Kargo après ouverture.
        if activityFamily == .small { return nil }
        return KargoReglagesPartages.masquerPinVerrouille ? nil : pin
    }

    var body: some View {
        if activityFamily == .small {
            KargoWatchLiveView(
                state: state, pct: pct, prog: prog, icone: icone,
                accent: accent, numeroSuivi: numeroSuivi, pin: pinEcranVerrouille
            )
        } else {
            ZStack(alignment: .bottomLeading) {
                Group {
                    if let carteImage {
                        Image(uiImage: carteImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: [Color(uiColor: .secondarySystemBackground), KargoPalette.noir],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: hauteurCarte)
                .clipped()

                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.18), location: 0),
                        .init(color: .black.opacity(0.60), location: 0.42),
                        .init(color: .black.opacity(0.94), location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        KargoIslandCarrierLogo(
                            transporteurId: state.transporteurId,
                            transporteurNom: state.transporteurNom,
                            taille: 20
                        )
                        Text(state.transporteurNom)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(state.statutLibelle.uppercased())
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.35)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.88), in: Capsule())
                    }

                    Text(state.nom)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)

                    HStack(spacing: 6) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.78))
                        Text(state.lieuActuel.isEmpty ? numeroSuivi : state.lieuActuel)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        Text(state.etaTexte.isEmpty ? badge : state.etaTexte)
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }

                    if let code = pinEcranVerrouille {
                        HStack(spacing: 5) {
                            Image(systemName: "key.fill")
                                .font(.system(size: 9, weight: .bold))
                            Text("Retrait")
                                .font(.system(size: 10, weight: .medium))
                            Spacer(minLength: 4)
                            Text(code)
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    KargoDeliveryMotion(state: state, progression: prog, accent: accent)
                        .frame(height: 10)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 9)
            }
            .frame(maxWidth: .infinity)
            .frame(height: hauteurCarte)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Suivi de \(state.nom), \(state.statutLibelle), \(pct) pour cent")
        }
    }
}

private struct KargoWatchLiveView: View {
    let state: KargoActivityAttributes.ContentState
    let pct: Int
    let prog: Double
    let icone: String
    let accent: Color
    let numeroSuivi: String
    let pin: String?

    private var lieuSecondaire: String {
        let lieu = state.lieuActuel.trimmingCharacters(in: .whitespacesAndNewlines)
        return lieu.isEmpty ? numeroSuivi : lieu
    }

    var body: some View {
        // La Live Activity Watch dispose d'une hauteur très réduite.
        // Trois rangées fixes évitent tout débordement vertical sur les petits boîtiers.
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                KargoIslandCarrierLogo(
                    transporteurId: state.transporteurId,
                    transporteurNom: state.transporteurNom,
                    taille: 16
                )
                Text(state.nom)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 4) {
                Circle().fill(accent).frame(width: 4, height: 4)
                Text(state.statutLibelle)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.58)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(state.etaTexte.isEmpty ? "Actif" : state.etaTexte)
                    .font(.system(size: 8, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: true, vertical: false)
            }

            KargoDeliveryMotion(state: state, progression: prog, accent: accent)
                .frame(height: 9)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.clear, for: .widget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Suivi de \(state.nom), \(state.statutLibelle), \(lieuSecondaire), \(pct) pour cent")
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
    let state: KargoActivityAttributes.ContentState
    let progression: Double
    let accent: Color

    private var progressionVehicule: Double {
        let valeur = progression.isFinite ? min(max(progression, 0), 1) : 0
        let destination = (state.modeRetraitLibelle ?? "")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
        let codePresent = !(state.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        // Un colis prêt au retrait (ou déjà muni de son code au point relais)
        // est arrivé à destination : le fourgon ne reste pas au départ du trajet.
        if state.isReadyForPickup { return 1.0 }
        if codePresent && (destination.contains("relais") || destination.contains("locker")) {
            return max(valeur, 0.94)
        }
        if state.statut == .delivered { return 1.0 }
        return valeur
    }

    private var couleurFourgon: Color {
        let identifiant = (state.transporteurId ?? "")
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
        switch identifiant {
        case "colissimo", "laposte", "pickup":
            return Color(red: 1.0, green: 0.78, blue: 0.08)
        case "dhl", "dhlexpress", "dhlpaket", "dhlecommerce":
            return Color(red: 0.88, green: 0.12, blue: 0.12)
        case "ups":
            return Color(red: 0.40, green: 0.23, blue: 0.12)
        default:
            return accent
        }
    }

    var body: some View {
        GeometryReader { geo in
            let value = progressionVehicule
            let inset: CGFloat = 9
            let travel = max(geo.size.width - inset * 2, 0)
            ZStack {
                // Piste complète et portion déjà parcourue : la progression reste
                // lisible même lorsque le fourgon est petit dans la Live Activity.
                Capsule()
                    .fill(.white.opacity(0.20))
                    .frame(width: travel, height: 3)
                    .position(x: inset + travel / 2, y: geo.size.height / 2 + 3)
                Capsule()
                    .fill(accent)
                    .frame(width: max(3, travel * value), height: 3)
                    .position(x: inset + max(3, travel * value) / 2, y: geo.size.height / 2 + 3)
                    .animation(.easeInOut(duration: 0.45), value: value)
                Circle()
                    .fill(.white.opacity(0.85))
                    .frame(width: 3, height: 3)
                    .position(x: geo.size.width - inset, y: geo.size.height / 2 + 3)
                Image(systemName: "box.truck.fill")
                    .font(.system(size: 14, weight: .bold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(couleurFourgon)
                    .shadow(color: couleurFourgon.opacity(0.55), radius: 4, y: 1)
                    // Le fourgon avance au même rythme que le remplissage de la barre.
                    .position(x: inset + travel * value, y: geo.size.height / 2 - 1)
                    .animation(.spring(response: 0.55, dampingFraction: 0.82), value: value)
            }
        }
        .frame(height: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progression du colis : \(Int((progressionVehicule * 100).rounded())) pour cent")
    }
}
