import SwiftUI

enum KargoPalette {
    static let cobalt = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.36, green: 0.56, blue: 1.00, alpha: 1)
            : UIColor(red: 0.11, green: 0.31, blue: 0.85, alpha: 1)
    })

    static let indigo = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.52, green: 0.54, blue: 1.00, alpha: 1)
            : UIColor(red: 0.27, green: 0.28, blue: 0.78, alpha: 1)
    })

    static let emeraude = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.20, green: 0.83, blue: 0.60, alpha: 1)
            : UIColor(red: 0.04, green: 0.58, blue: 0.41, alpha: 1)
    })

    static let ambre = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.98, green: 0.73, blue: 0.26, alpha: 1)
            : UIColor(red: 0.82, green: 0.46, blue: 0.02, alpha: 1)
    })

    static let cyan = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.28, green: 0.78, blue: 0.98, alpha: 1)
            : UIColor(red: 0.02, green: 0.52, blue: 0.78, alpha: 1)
    })

    static let carmin = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 0.99, green: 0.40, blue: 0.48, alpha: 1)
            : UIColor(red: 0.80, green: 0.11, blue: 0.24, alpha: 1)
    })

    static let fondClair = Color(uiColor: .systemGroupedBackground)
}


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
    case cobalt, indigo, emeraude, ocean

    static let key = "kargo_accent_v1"
    var id: String { rawValue }

    var nom: String {
        switch self {
        case .cobalt: return "Cobalt"
        case .indigo: return "Indigo"
        case .emeraude: return "Émeraude"
        case .ocean: return "Océan"
        }
    }

    var couleur: Color {
        switch self {
        case .cobalt: return KargoPalette.cobalt
        case .indigo: return KargoPalette.indigo
        case .emeraude: return KargoPalette.emeraude
        case .ocean: return KargoPalette.cyan
        }
    }
}

struct KargoGlassBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            LinearGradient(
                colors: scheme == .dark
                    ? [
                        Color(red: 0.05, green: 0.10, blue: 0.22).opacity(0.65),
                        Color.clear,
                        Color(red: 0.04, green: 0.15, blue: 0.20).opacity(0.35),
                    ]
                    : [
                        Color(red: 0.84, green: 0.91, blue: 1.00).opacity(0.75),
                        Color.clear,
                        Color(red: 0.88, green: 0.96, blue: 0.95).opacity(0.45),
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        }
    }
}

/// Échelle unifiée des rayons continus Liquid Glass (3 niveaux).
enum KargoRayon {
    /// Blocs primaires : carte vedette, carte statut, mini-carte, point relais, historique.
    static let primaire: CGFloat = 24
    /// Cartes de liste et blocs secondaires.
    static let secondaire: CGFloat = 16
    /// Icônes et tuiles internes.
    static let tuile: CGFloat = 10
}

private struct KargoSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if interactive && !reduceTransparency {
            content.glassEffect(.regular.interactive(), in: .rect(cornerRadius: cornerRadius, style: .continuous))
        } else if reduceTransparency {
            content
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.10), lineWidth: 0.8))
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.06), lineWidth: 0.6))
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
        } else {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: .capsule)
        }
    }
}

extension View {
    /// Surface conforme HIG iOS 26 : matériau système sobre pour le contenu statique, Liquid Glass pour les contrôles interactifs.
    func kargoGlassCard(cornerRadius: CGFloat = KargoRayon.primaire, interactive: Bool = false) -> some View {
        self.modifier(KargoSurfaceModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    /// Carte de contenu statique explicite (matériau système + contraste clair/sombre + Reduce Transparency).
    func kargoContentCard(cornerRadius: CGFloat = KargoRayon.primaire) -> some View {
        self.modifier(KargoSurfaceModifier(cornerRadius: cornerRadius, interactive: false))
    }

    func kargoGlassCapsule(interactive: Bool = false) -> some View {
        self.modifier(KargoGlassCapsuleModifier(interactive: interactive))
    }
}

struct StatutBadge: View {
    let statut: StatutColis

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: statut.symbole)
                .font(.caption2.weight(.semibold))
            Text(statut.libelle)
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(statut.couleur)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(statut.couleur.opacity(0.14), in: .capsule)
    }
}

/// Courbes d'animation Kargo (spec Design UI v1.0.27).
enum KargoAnim {
    /// Vrai pendant XCUITest : coupe uniquement les animations en boucle infinie (sinon l'app n'atteint jamais l'inactivité).
    static let estEnTestUI: Bool = ProcessInfo.processInfo.arguments.contains("--ui-testing") || ProcessInfo.processInfo.arguments.contains("--uitest")
    static func interaction(_ reduce: Bool) -> Animation { reduce ? .easeInOut(duration: 0.15) : .snappy(duration: 0.28, extraBounce: 0.04) }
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

struct BarreEtapes: View {
    let statut: StatutColis
    let progression: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var affichee: Double = 0

    private let etapes: [StatutColis] = [.ordered, .shipped, .inTransit, .outForDelivery, .delivered]

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let w = geo.size.width
                let p = min(max(affichee, 0.06), 1.0)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.10))
                        .frame(height: 6)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.accentColor, statut.couleur],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: w * p, height: 6)
                }
            }
            .frame(height: 6)
            .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.55)) { affichee = progression } }
            .onChange(of: progression) { _, v in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.55)) { affichee = v } }

            HStack(spacing: 4) {
                ForEach(Array(etapes.enumerated()), id: \.offset) { idx, st in
                    let align: Alignment = idx == 0 ? .leading : (idx == etapes.count - 1 ? .trailing : .center)
                    Text(st.libelleCourt)
                        .font(.caption2.weight(idx <= statut.etapeIndex ? .semibold : .regular))
                        .foregroundStyle(idx <= statut.etapeIndex ? statut.couleur : .secondary)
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
