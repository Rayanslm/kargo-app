import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

// MARK: - Palette sémantique adaptative (clair / sombre)

enum KargoPalette {
    // Noir profond en sombre et gris perle en clair pour détacher les surfaces.
    static let fond = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.black
            : UIColor(red: 0.91, green: 0.92, blue: 0.94, alpha: 1)
    })

    static let encre = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1)
            : UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1)
    })

    /// Blanc principal adouci pour les grands titres sur surface sombre, tout en gardant un contraste élevé.
    static let encreAdoucie = Color(red: 0.87, green: 0.89, blue: 0.92)

    static let encreInverse = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.075, green: 0.095, blue: 0.135, alpha: 1)
            : UIColor(red: 0.965, green: 0.970, blue: 0.980, alpha: 1)
    })

    static let graphite = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.78, green: 0.80, blue: 0.83, alpha: 1)
            : UIColor(red: 0.20, green: 0.21, blue: 0.25, alpha: 1)
    })

    // Accents sobres désaturés (uniquement sur micro-indicateurs ou choix explicite)
    /// Bleu système natif Apple (identique à Apple TV / Apple Music pour la barre Liquid Glass).
    static let bleuApple = Color(uiColor: .systemBlue)

    static let cobalt = Color(uiColor: .systemBlue)

    static let indigo = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.56, green: 0.58, blue: 0.86, alpha: 1)
            : UIColor(red: 0.32, green: 0.34, blue: 0.62, alpha: 1)
    })

    static let emeraude = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.25, green: 0.78, blue: 0.57, alpha: 1)
            : UIColor(red: 0.09, green: 0.54, blue: 0.38, alpha: 1)
    })

    static let ambre = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.92, green: 0.71, blue: 0.34, alpha: 1)
            : UIColor(red: 0.70, green: 0.45, blue: 0.10, alpha: 1)
    })

    static let cyan = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.42, green: 0.72, blue: 0.86, alpha: 1)
            : UIColor(red: 0.14, green: 0.46, blue: 0.62, alpha: 1)
    })

    static let carmin = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.92, green: 0.38, blue: 0.44, alpha: 1)
            : UIColor(red: 0.76, green: 0.17, blue: 0.25, alpha: 1)
    })

    static let fondClair = Color(red: 0.91, green: 0.92, blue: 0.94)
    static let noir = Color.black

    /// Accent global unique de l'interface, conservant le choix enregistré dans les réglages.
    static var accent: Color {
        KargoAccent(rawValue: UserDefaults.standard.string(forKey: KargoAccent.key) ?? "monochrome")?.couleur
            ?? encre
    }

    static let surfaceCalme = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.078, green: 0.094, blue: 0.125, alpha: 1)
            : UIColor(red: 0.88, green: 0.90, blue: 0.93, alpha: 1)
    })

    static let surfaceSubtile = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.085)
            : UIColor.black.withAlphaComponent(0.035)
    })

    static let bordureSubtile = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.10)
            : UIColor.black.withAlphaComponent(0.075)
    })

    /// Teinte de marque par transporteur ; repli sur la couleur fournie pour les IDs inconnus.
    static func couleurTransporteur(_ carrierId: String, fallback: Color = encre) -> Color {
        let id = carrierId.lowercased().filter { $0.isLetter || $0.isNumber }
        switch id {
        case "chronopost", "shop2shop": return Color(red: 0.91, green: 0.29, blue: 0.08)
        case "colissimo", "laposte", "pickup": return Color(red: 0.94, green: 0.72, blue: 0.02)
        case "mondialrelay": return Color(red: 0.94, green: 0.39, blue: 0.08)
        case "relaiscolis": return Color(red: 0.88, green: 0.28, blue: 0.10)
        case "dpd": return Color(red: 0.83, green: 0.02, blue: 0.13)
        case "gls": return Color(red: 0.05, green: 0.30, blue: 0.55)
        case "ups": return Color(red: 0.38, green: 0.22, blue: 0.13)
        case "dhl", "dhlexpress", "dhlpaket", "dhlecommerce": return Color(red: 0.84, green: 0.04, blue: 0.10)
        case "fedex": return Color(red: 0.35, green: 0.16, blue: 0.53)
        case "inpost": return Color(red: 0.08, green: 0.48, blue: 0.38)
        case "amazon", "swiship": return Color(red: 0.96, green: 0.53, blue: 0.08)
        case "vintedgo": return Color(red: 0.08, green: 0.49, blue: 0.48)
        case "cainiao": return Color(red: 0.88, green: 0.43, blue: 0.08)
        case "colisprive": return Color(red: 0.34, green: 0.28, blue: 0.60)
        case "postnl": return Color(red: 0.86, green: 0.27, blue: 0.10)
        case "bpost": return Color(red: 0.10, green: 0.34, blue: 0.62)
        case "royalmail": return Color(red: 0.58, green: 0.10, blue: 0.19)
        case "usps": return Color(red: 0.08, green: 0.34, blue: 0.68)
        default: return fallback
        }
    }

    /// Fondu continu du Hero vers le fond de l'application, sans bord dur sous le bandeau.
    static func heroBlend(for scheme: ColorScheme) -> LinearGradient {
        heroBottomFade(scheme)
    }

    /// Fondu du Hero raccordé au fond sémantique en clair comme en sombre.
    static func heroBottomFade(_ scheme: ColorScheme) -> LinearGradient {
        let scrim = background(for: scheme)
        return LinearGradient(
            stops: [
                .init(color: .clear, location: 0.00),
                .init(color: .clear, location: 0.42),
                .init(color: scrim.opacity(0.05), location: 0.54),
                .init(color: scrim.opacity(0.13), location: 0.64),
                .init(color: scrim.opacity(0.27), location: 0.74),
                .init(color: scrim.opacity(0.49), location: 0.84),
                .init(color: scrim.opacity(0.77), location: 0.93),
                .init(color: scrim, location: 1.00)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // API de compatibilité pour les composants adaptatifs Kargo 3.2.
    // Les couleurs restent reliées à la palette sémantique déjà utilisée dans l'application.
    static func background(for scheme: ColorScheme) -> Color {
        scheme == .dark ? noir : fondClair
    }

    static func card(for scheme: ColorScheme) -> Color {
        surfaceCalme
    }

    static func surface(for scheme: ColorScheme) -> Color {
        surfaceSubtile
    }

    static func border(for scheme: ColorScheme) -> Color {
        bordureSubtile
    }

    static func primaryText(for scheme: ColorScheme) -> Color {
        encre
    }

    static func secondaryText(for scheme: ColorScheme) -> Color {
        graphite
    }

    static func scrim(for scheme: ColorScheme) -> LinearGradient {
        let base = background(for: scheme)
        return LinearGradient(
            stops: [
                .init(color: Color.black.opacity(0.72), location: 0.0),
                .init(color: Color.black.opacity(0.35), location: 0.45),
                .init(color: base.opacity(0.92), location: 0.88),
                .init(color: base, location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Une seule teinte pour les états normaux ; le rouge reste réservé aux incidents.
    static func pointStatut(_ statut: StatutColis) -> Color {
        statut == .exception ? carmin : accent
    }
}

// MARK: - Apparence & Accent

enum KargoApparence: String, CaseIterable, Identifiable {
    case systeme
    case clair
    case sombre

    static let key = KargoReglagesPartages.apparenceKey
    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .systeme: return "Système"
        case .clair: return "Clair"
        case .sombre: return "Sombre"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .systeme: return nil
        case .clair: return .light
        case .sombre: return .dark
        }
    }
}

enum KargoAccent: String, CaseIterable, Identifiable {
    case monochrome, cobalt, indigo, emeraude, ocean

    static let key = "kargo_accent_v1"
    var id: String { rawValue }

    var nom: String {
        switch self {
        case .monochrome: return "Sobre (Monochrome)"
        case .cobalt: return "Cobalt"
        case .indigo: return "Indigo"
        case .emeraude: return "Émeraude"
        case .ocean: return "Océan"
        }
    }

    var couleur: Color {
        switch self {
        case .monochrome: return KargoPalette.graphite
        case .cobalt: return KargoPalette.cobalt
        case .indigo: return KargoPalette.indigo
        case .emeraude: return KargoPalette.emeraude
        case .ocean: return KargoPalette.cyan
        }
    }
}

// MARK: - Fond atmosphérique Liquid Glass

struct KargoGlassBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        KargoPalette.background(for: colorScheme)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

// MARK: - Échelle des rayons continus

enum KargoRayon {
    /// Blocs primaires : carte vedette, carte statut, mini-carte, coffre-fort retrait, galerie POD, historique.
    static let primaire: CGFloat = 24
    /// Cartes de liste et blocs secondaires.
    static let secondaire: CGFloat = 18
    /// Icônes, monogrammes et tuiles internes.
    static let tuile: CGFloat = 12
}

// MARK: - Mise en page partagée (réserve sous Tab Bar flottante iOS 26)

enum KargoLayout {
    /// Réserve inférieure uniforme au-dessus de la Tab Bar flottante Liquid Glass iOS 26.
    static let margeBasTabBar: CGFloat = 96
}

// MARK: - Surfaces hiérarchisées (HIG iOS 26 : contenu calme vs Liquid Glass interactif)

private struct KargoSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if interactive && !reduceTransparency {
            content
                // Le verre interactif reste translucide : le contraste vient d'un liseré
                // adaptatif et d'un reflet supérieur, pas d'un fond opaque.
                .background {
                    shape.fill(colorScheme == .dark ? Color.black.opacity(0.16) : Color.white.opacity(0.18))
                }
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: cornerRadius, style: .continuous))
                .overlay {
                    shape.strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.30) : Color.black.opacity(0.19),
                        lineWidth: 1
                    )
                }
                .overlay(alignment: .top) {
                    shape.trim(from: 0.02, to: 0.48)
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.22 : 0.42), lineWidth: 0.7)
                        .allowsHitTesting(false)
                }
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.20 : 0.10), radius: 9, y: 3)
        } else if reduceTransparency {
            content
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.18 : 0.11), lineWidth: 0.8))
        } else {
            content
                .background(KargoPalette.surfaceCalme, in: shape)
                .overlay(shape.strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.65))
                .shadow(
                    color: colorScheme == .dark ? .clear : .black.opacity(0.045),
                    radius: 10,
                    y: 4
                )
        }
    }
}

private struct KargoHeroSurfaceModifier: ViewModifier {
    let tintColor: Color
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            content
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
                .overlay(shape.strokeBorder(KargoPalette.bordureSubtile, lineWidth: 1))
        } else {
            content
                .background {
                    shape
                        .fill(KargoPalette.surfaceCalme.opacity(colorScheme == .dark ? 0.82 : 0.90))
                        .overlay {
                            shape.fill(
                                LinearGradient(
                                    colors: [
                                        tintColor.opacity(colorScheme == .dark ? 0.075 : 0.045),
                                        .clear
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        }
                }
                .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius, style: .continuous))
                .overlay(shape.strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75))
                .shadow(
                    color: colorScheme == .dark ? .clear : .black.opacity(0.04),
                    radius: 10,
                    y: 4
                )
        }
    }
}

private struct KargoGlassCapsuleModifier: ViewModifier {
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: .capsule)
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8))
        } else if interactive {
            content
                .background(Color(uiColor: .systemBackground).opacity(0.10), in: .capsule)
                .glassEffect(.regular.interactive(), in: .capsule)
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.9))
                .overlay(alignment: .top) {
                    Capsule().trim(from: 0.08, to: 0.46)
                        .stroke(Color.white.opacity(0.34), lineWidth: 0.65)
                        .padding(.horizontal, 1)
                        .allowsHitTesting(false)
                }
                .shadow(color: Color.black.opacity(0.12), radius: 6, y: 2)
        } else {
            content
                .background(KargoPalette.surfaceCalme.opacity(0.96), in: .capsule)
                .overlay(Capsule().strokeBorder(KargoPalette.bordureSubtile, lineWidth: 0.75))
                .shadow(color: KargoPalette.noir.opacity(0.045), radius: 6, y: 2)
        }
    }
}

extension View {
    /// Surface HIG iOS 26 : contenu statique calme ou Liquid Glass interactif pour les contrôles/HUD/carrousels.
    func kargoGlassCard(cornerRadius: CGFloat = KargoRayon.primaire, interactive: Bool = false) -> some View {
        self.modifier(KargoSurfaceModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    /// Carte de contenu calme haute lisibilité (listes, fiches, stats).
    func kargoContentCard(cornerRadius: CGFloat = KargoRayon.primaire) -> some View {
        self.modifier(KargoSurfaceModifier(cornerRadius: cornerRadius, interactive: false))
    }

    /// Carte vedette Liquid Glass façon Boarding-Pass avec teinte sémantique discrète.
    func kargoHeroCard(tint: Color, cornerRadius: CGFloat = KargoRayon.primaire) -> some View {
        self.modifier(KargoHeroSurfaceModifier(tintColor: tint, cornerRadius: cornerRadius))
    }

    func kargoGlassCapsule(interactive: Bool = false) -> some View {
        self.modifier(KargoGlassCapsuleModifier(interactive: interactive))
    }

    /// Applique une réserve inférieure uniforme et un fondu doux sous la Tab Bar flottante iOS 26.
    func kargoMargeBasTabBar() -> some View {
        self
            .contentMargins(.bottom, KargoLayout.margeBasTabBar, for: .scrollContent)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
    }
}

// MARK: - Monogramme Transporteur

struct KargoCarrierMonogram: View {
    let transporteur: Transporteur
    var couleurAccent: Color? = nil
    var taille: CGFloat = 42
    var estLive: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var couleur: Color {
        couleurAccent ?? KargoPalette.couleurTransporteur(transporteur.id)
    }

    private var assetName: String? {
        let id = transporteur.id.lowercased().filter { $0.isLetter || $0.isNumber }
        switch id {
        case "chronopost", "shop2shop": return "KargoCarrierChronopostWordmark"
        case "colissimo": return "KargoCarrierColissimoWordmark"
        case "laposte", "pickup": return "KargoCarrierLaPosteWordmark"
        case "mondialrelay": return "KargoCarrierMondialRelayWordmark"
        case "relaiscolis": return "KargoCarrierRelaisColis"
        case "dpd": return "KargoCarrierDPDWordmark"
        case "gls": return "KargoCarrierGLSWordmark"
        case "ups": return "KargoCarrierUPSWordmark"
        case "fedex": return "KargoCarrierFedExWordmark"
        case "dhl", "dhlexpress", "dhlpaket", "dhlecommerce": return "KargoCarrierDHLWordmark"
        case "inpost": return "KargoCarrierInPostWordmark"
        case "amazon", "swiship": return "KargoCarrierAmazonWordmark"
        case "vintedgo": return "KargoCarrierVintedGoWordmark"
        case "cainiao": return "KargoCarrierCainiaoWordmark"
        case "colisprive": return "KargoCarrierColisPriveWordmark"
        case "postnl": return "KargoCarrierPostNLWordmark"
        case "bpost": return "KargoCarrierBPostWordmark"
        case "royalmail": return "KargoCarrierRoyalMailWordmark"
        case "usps": return "KargoCarrierUSPSWordmark"
        default: return nil
        }
    }

    private var initiales: String {
        switch transporteur.id.lowercased().filter({ $0.isLetter || $0.isNumber }) {
        case "chronopost": return "CP"
        case "colissimo": return "CO"
        case "laposte": return "LP"
        case "mondialrelay": return "MR"
        case "cainiao": return "CN"
        case "inpost": return "IN"
        case "vintedgo", "vinted_go": return "VG"
        case "dhl", "dhlexpress", "dhlpaket", "dhlecommerce": return "DH"
        case "ups": return "UP"
        case "fedex": return "FX"
        case "amazon", "swiship": return "AZ"
        case "dpd": return "DP"
        case "gls": return "GL"
        case "relaiscolis": return "RC"
        case "colisprive": return "PR"
        case "postnl": return "NL"
        case "bpost": return "BP"
        case "royalmail": return "RM"
        case "usps": return "US"
        default:
            let mots = transporteur.nom
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            if mots.count >= 2 {
                return String(mots[0].prefix(1) + mots[1].prefix(1)).uppercased()
            }
            return String((mots.first ?? transporteur.nom).prefix(2)).uppercased()
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            // Logotype officiel, conservé entier et sans tuile décorative.
            if let assetName {
                Image(assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: taille * 1.55, height: taille)
            } else {
                Text(initiales)
                    .font(.system(size: taille * 0.31, weight: .black, design: .rounded))
                    .tracking(-0.7)
                    .foregroundStyle(couleur)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(width: taille, height: taille)
            }

            if estLive {
                Circle()
                    .fill(KargoPalette.accent)
                    .frame(width: max(9, taille * 0.22), height: max(9, taille * 0.22))
                    .overlay(Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 2))
                    .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion && !KargoAnim.estEnTestUI)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(transporteur.nom)
    }
}

// MARK: - Marqueur de colis uniforme pour les cartes MapKit

struct KargoParcelMapMarker: View {
    let symbol: String
    let accent: Color
    var selected: Bool = false
    var size: CGFloat = 34
    var rotationRadians: Double = 0
    var mode: ModeTransportCarte? = nil
    var animable: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    private var symboleAnime: some View {
        if animable, let mode, selected, !reduceMotion, !KargoAnim.estEnTestUI {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(accent)
                .phaseAnimator([false, true]) { image, phase in
                    image
                        .rotationEffect(.radians(rotationRadians + (phase ? mode.amplitudeInclinaison : -mode.amplitudeInclinaison)))
                        .offset(
                            x: phase ? mode.amplitudeHorizontale : -mode.amplitudeHorizontale,
                            y: phase ? -mode.amplitudeVerticale : mode.amplitudeVerticale
                        )
                        .scaleEffect(phase ? 1.045 : 0.96)
                } animation: { _ in
                    .easeInOut(duration: mode.dureeAnimation)
                }
        } else {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(accent)
                .rotationEffect(.radians(rotationRadians))
                .symbolEffect(
                    .pulse,
                    options: .repeating,
                    isActive: animable && selected && mode == nil && !reduceMotion && !KargoAnim.estEnTestUI
                )
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .fill(KargoPalette.surfaceCalme)
            symboleAnime
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(selected ? 0.16 : 0.09), radius: selected ? 5 : 3, y: 2)
        .accessibilityHidden(true)
    }
}

// MARK: - Séparateur perforé Boarding-Pass (Apple Wallet / Flighty)

struct BoardingPassDivider: View {
    var couleur: Color = .primary.opacity(0.16)
    var margeHorizontale: CGFloat = 18

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { geo in
                let y = geo.size.height / 2
                Path { path in
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: max(0, geo.size.width), y: y))
                }
                .stroke(
                    LinearGradient(
                        colors: [couleur.opacity(0.35), couleur, couleur, couleur.opacity(0.35)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [4, 5])
                )
            }
            .frame(height: 6)
        }
        .padding(.horizontal, margeHorizontale)
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

// MARK: - Badge statut raffiné

struct StatutBadge: View {
    let statut: StatutColis
    var compact: Bool = false
    var surCarte: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let couleurTexte = surCarte
            ? (colorScheme == .dark ? KargoPalette.graphite : KargoPalette.encre)
            : (colorScheme == .dark ? KargoPalette.graphite : Color.white.opacity(0.94))
        let couleurFond = surCarte
            ? (colorScheme == .dark ? Color.white.opacity(0.055) : KargoPalette.surfaceSubtile)
            : Color.white.opacity(colorScheme == .dark ? 0.055 : 0.10)
        let couleurBordure = surCarte
            ? (colorScheme == .dark ? Color.white.opacity(0.07) : KargoPalette.bordureSubtile)
            : Color.white.opacity(colorScheme == .dark ? 0.07 : 0.12)
        HStack(alignment: .center, spacing: compact ? 5 : 6) {
            Image(systemName: statut.symbole)
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                .foregroundStyle(couleurTexte.opacity(0.88))
                .accessibilityHidden(true)
            Text(statut.libelle.uppercased())
                .font((compact ? Font.caption2 : Font.caption).weight(.semibold))
                .tracking(dynamicTypeSize.isAccessibilitySize ? 0.45 : 0.8)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .fixedSize(horizontal: false, vertical: dynamicTypeSize.isAccessibilitySize)
        }
        .foregroundStyle(couleurTexte)
        .padding(.horizontal, compact ? (dynamicTypeSize.isAccessibilitySize ? 7 : 9) : 11)
        .padding(.vertical, compact ? 5 : 6)
        .background(couleurFond, in: Capsule())
        .overlay(Capsule().strokeBorder(couleurBordure, lineWidth: 0.7))
    }
}

// MARK: - Rétraction du bandeau d'accueil pilotée par le scroll

enum KargoScrollChrome {
    private static func borne(_ progression: CGFloat) -> CGFloat {
        min(max(progression.isFinite ? progression : 0, 0), 1)
    }
    static func opacity(_ progression: CGFloat) -> Double { Double(1 - borne(progression)) }
    static func offset(_ progression: CGFloat) -> CGFloat { -28 * borne(progression) }
    // Le bandeau cesse immédiatement de capter les gestes et de polluer VoiceOver
    // dès que le défilement a commencé ; le fondu visuel, lui, reste progressif.
    static func estInteractif(_ progression: CGFloat) -> Bool { borne(progression) < 0.01 }
    static func estAccessible(_ progression: CGFloat) -> Bool { borne(progression) < 0.01 }
}

// MARK: - Courbes d'animation Kargo

enum KargoAnim {
    /// Vrai pendant XCUITest : coupe uniquement les animations en boucle infinie.
    static let estEnTestUI: Bool = ProcessInfo.processInfo.arguments.contains("--ui-testing") || ProcessInfo.processInfo.arguments.contains("--uitest")
    static func interaction(_ reduce: Bool) -> Animation { reduce ? .easeInOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.88, blendDuration: 0.12) }
    static func swipe(_ reduce: Bool) -> Animation { reduce ? .easeInOut(duration: 0.16) : .spring(response: 0.48, dampingFraction: 0.90, blendDuration: 0.16) }
    static func layout(_ reduce: Bool) -> Animation { reduce ? .easeInOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.86) }
    static func progression(_ reduce: Bool) -> Animation { reduce ? .easeInOut(duration: 0.15) : .easeOut(duration: 0.50) }
    static func camera(_ reduce: Bool) -> Animation { reduce ? .easeInOut(duration: 0.15) : .easeInOut(duration: 0.45) }
}

/// Apparition en cascade discrète (6 premiers éléments max).
struct ApparitionCascade: ViewModifier {
    let index: Int
    var decalage: CGFloat = 10
    var pas: Double = 0.035
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    func body(content: Content) -> some View {
        let animer = index < 6 && !reduceMotion && !KargoAnim.estEnTestUI
        content
            .opacity(!animer || visible ? 1 : 0.01)
            .offset(y: (!animer || visible) ? 0 : decalage)
            .onAppear {
                guard animer, !visible else { return }
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86).delay(Double(index) * pas)) {
                    visible = true
                }
            }
            .task {
                guard animer, !visible else { return }
                try? await Task.sleep(for: .milliseconds(350))
                if !visible {
                    withAnimation(.easeOut(duration: 0.2)) {
                        visible = true
                    }
                }
            }
    }
}

// MARK: - Rails de progression & itinéraire

struct KargoMiniRail: View {
    let progression: Double
    let couleur: Color

    private var p: Double {
        guard progression.isFinite else { return 0.06 }
        return min(max(progression, 0.06), 1.0)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.10))
                    .frame(height: 3)
                Capsule()
                    .fill(couleur.opacity(0.92))
                    .frame(width: max(10, w * p), height: 3.5)
                Capsule()
                    .fill(couleur)
                    .frame(width: 5, height: 3)
                    .offset(x: max(0, min(w - 5, w * p - 2.5)))
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 10)
    }
}

struct KargoRouteRail: View {
    let colis: Colis
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var affichee: Double = 0

    private let etapes: [StatutColis] = [.ordered, .shipped, .inTransit, .outForDelivery, .delivered]

    private var origineLabel: String {
        let firstPlace = colis.etapes.min(by: { $0.date < $1.date })?.lieu.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !firstPlace.isEmpty { return firstPlace }
        return colis.marchand.isEmpty ? "Expédition" : colis.marchand
    }

    private var destinationLabel: String {
        if let relais = colis.noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines), !relais.isEmpty {
            return relais.components(separatedBy: ",").first ?? relais
        }
        let actuel = colis.lieuExactAffiche.trimmingCharacters(in: .whitespacesAndNewlines)
        return actuel.isEmpty ? "Destination" : actuel
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "shippingbox")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(origineLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 8)
                HStack(spacing: 5) {
                    Text(destinationLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Image(systemName: colis.estEnPointRelais ? "lock.open.fill" : "mappin.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(KargoPalette.pointStatut(colis.statutEffectif))
                }
                .layoutPriority(1)
            }

            BarreEtapes(statut: colis.statutEffectif, progression: colis.progression)
        }
        .onAppear { affichee = colis.progression }
    }
}

struct BarreEtapes: View {
    let statut: StatutColis
    let progression: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var affichee: Double = 0

    private let etapes: [StatutColis] = [.ordered, .shipped, .inTransit, .outForDelivery, .delivered]

    var body: some View {
        let fillColor: Color = statut.couleur
        VStack(spacing: 8) {
            GeometryReader { geo in
                let w = geo.size.width
                let p = min(max(affichee.isFinite ? affichee : 0.06, 0.06), 1.0)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.10))
                        .frame(height: 4.5)
                    Capsule()
                        .fill(fillColor.opacity(0.90))
                        .frame(width: max(12, w * p), height: 4.5)
                    Capsule()
                        .fill(fillColor)
                        .frame(width: 5, height: 4)
                        .offset(x: max(0, min(w - 5, w * p - 2.5)))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 12)
            .onAppear { withAnimation(reduceMotion || KargoAnim.estEnTestUI ? nil : .easeOut(duration: 0.55)) { affichee = progression } }
            .onChange(of: progression) { _, v in withAnimation(reduceMotion || KargoAnim.estEnTestUI ? nil : .easeOut(duration: 0.55)) { affichee = v } }

            HStack(spacing: 4) {
                ForEach(Array(etapes.enumerated()), id: \.offset) { idx, st in
                    let align: Alignment = idx == 0 ? .leading : (idx == etapes.count - 1 ? .trailing : .center)
                    Text(st.libelleCourt)
                        .font(.caption2.weight(idx <= statut.etapeIndex ? .semibold : .regular))
                        .foregroundStyle(idx <= statut.etapeIndex ? Color.primary : Color.secondary.opacity(0.75))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .frame(maxWidth: .infinity, alignment: align)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - QR Code CoreImage haute netteté réutilisable

struct KargoQRCodeView: View {
    let valeur: String
    var taille: CGFloat = 88

    private static let ciContext = CIContext()

    private var imageQR: UIImage? {
        let propre = valeur.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty, let data = propre.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cg = Self.ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    var body: some View {
        Group {
            if let img = imageQR {
                Image(uiImage: img)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(6)
                    .frame(width: taille, height: taille)
                    .background(Color.white, in: .rect(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(KargoPalette.noir.opacity(0.08), lineWidth: 0.6)
                    )
            } else {
                Image(systemName: "qrcode")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: taille, height: taille)
            }
        }
        .accessibilityLabel("QR code de retrait")
    }
}

// MARK: - Visionneuse plein écran zoomable (POD Transporteur & Preuve personnelle)

struct PreuvePhotoZoomSheet: View {
    let image: UIImage
    let titre: String
    var sousTitre: String? = nil
    var legende: String? = nil
    var urlPortailOfficiel: URL? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1.0
    @State private var baseScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var afficherPortail = false

    private var imageTransferable: Image {
        Image(uiImage: image)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                KargoPalette.noir.ignoresSafeArea()

                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                let proposed = baseScale * value.magnification
                                scale = min(max(proposed, 1.0), 4.5)
                            }
                            .onEnded { _ in
                                baseScale = scale
                                if scale <= 1.02 {
                                    withAnimation(.snappy) {
                                        scale = 1.0
                                        baseScale = 1.0
                                        offset = .zero
                                        lastOffset = .zero
                                    }
                                }
                            }
                    )
                    .simultaneousGesture(
                        DragGesture()
                            .onChanged { value in
                                guard scale > 1.05 else { return }
                                offset = CGSize(
                                    width: lastOffset.width + value.translation.width,
                                    height: lastOffset.height + value.translation.height
                                )
                            }
                            .onEnded { _ in
                                lastOffset = offset
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.snappy(duration: 0.28)) {
                            if scale > 1.2 {
                                scale = 1.0
                                baseScale = 1.0
                                offset = .zero
                                lastOffset = .zero
                            } else {
                                scale = 2.4
                                baseScale = 2.4
                            }
                        }
                    }
                    .padding(12)

                if (sousTitre != nil && !(sousTitre?.isEmpty ?? true)) || (legende != nil && !(legende?.isEmpty ?? true)) || urlPortailOfficiel != nil {
                    VStack {
                        Spacer()
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                if let sousTitre, !sousTitre.isEmpty {
                                    Text(sousTitre)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white.opacity(0.92))
                                }
                                if let legende, !legende.isEmpty {
                                    Text(legende)
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.72))
                                        .lineLimit(2)
                                }
                            }
                            Spacer(minLength: 8)
                            if urlPortailOfficiel != nil {
                                Button {
                                    afficherPortail = true
                                } label: {
                                    Label("Portail", systemImage: "safari")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(.white.opacity(0.18), in: .capsule)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(.ultraThinMaterial, in: .rect(cornerRadius: 18, style: .continuous))
                        .environment(\.colorScheme, .dark)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                    }
                }
            }
            .navigationTitle(titre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: imageTransferable, preview: SharePreview(titre, image: imageTransferable)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
            .sheet(isPresented: $afficherPortail) {
                if let url = urlPortailOfficiel {
                    SafariView(url: url).ignoresSafeArea()
                }
            }
        }
    }
}
