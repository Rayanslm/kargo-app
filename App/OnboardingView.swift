import SwiftUI

struct OnboardingView: View {
    @AppStorage("kargo_onboarding_done_v1") private var onboardingDone = false
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    private struct EtapeIntro: Identifiable {
        let id: Int
        let icone: String
        let couleur: Color
        let titre: String
        let description: String
        let points: [(String, String)]
    }

    private let pages: [EtapeIntro] = [
        EtapeIntro(
            id: 0,
            icone: "map.fill",
            couleur: KargoPalette.cobalt,
            titre: "Suivi universel & carte précise",
            description: "Suis plus de \(Transporteur.tous.count) transporteurs en un seul endroit et localise chaque colis et point relais avec une précision de rue.",
            points: [
                ("shippingbox.fill", "Auto-détection Colissimo, Chronopost, Mondial Relay, UPS, DHL…"),
                ("location.fill.viewfinder", "Zoom précis, trajet complet et itinéraire Plans en 1 tap"),
                ("barcode.viewfinder", "Scan code-barres/QR avec lampe torche et collage intelligent"),
            ]
        ),
        EtapeIntro(
            id: 1,
            icone: "envelope.badge.fill",
            couleur: KargoPalette.emeraude,
            titre: "Gmail & codes de retrait auto",
            description: "Connecte ta boîte Gmail via mot de passe d'application chiffré sur ton mini-PC. Kargo extrait tout automatiquement.",
            points: [
                ("lock.open.fill", "Codes PIN et casiers détectés (Mondial Relay, Vinted Go, Amazon)"),
                ("calendar.badge.clock", "Dates limites de retrait et rappels automatiques la veille"),
                ("mappin.and.ellipse", "Adresses de point relais épinglées automatiquement sur la carte"),
            ]
        ),
        EtapeIntro(
            id: 2,
            icone: "iphone.and.arrow.forward",
            couleur: KargoPalette.indigo,
            titre: "Widgets, Live Activities & synchro",
            description: "Garde l'œil sur tes livraisons depuis l'écran verrouillé, la Dynamic Island et tous tes appareils Apple.",
            points: [
                ("platter.filled.top.iphone", "Live Activity et widgets affichant ton code de retrait"),
                ("arrow.triangle.2.circlepath", "Synchro iPhone ↔ iPad privée via ton mini-PC (sans iCloud)"),
                ("bell.badge.fill", "Alertes push 15 min app fermée et protection par jeton Bearer"),
            ]
        ),
    ]

    var body: some View {
        ZStack {
            KargoGlassBackground()

            VStack(spacing: 0) {
                HStack {
                    HStack(spacing: 8) {
                        Image(systemName: "shippingbox.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Color.accentColor, in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
                        Text("Kargo")
                            .font(.headline)
                    }
                    Spacer()
                    Button("Passer") {
                        terminer()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .kargoGlassCapsule(interactive: true)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)

                TabView(selection: $page) {
                    ForEach(pages) { p in
                        VStack(spacing: 24) {
                            Spacer(minLength: 10)

                            ZStack {
                                Circle()
                                    .fill(p.couleur.opacity(0.16))
                                    .frame(width: 132, height: 132)
                                Circle()
                                    .fill(p.couleur.opacity(0.28))
                                    .frame(width: 96, height: 96)
                                Image(systemName: p.icone)
                                    .font(.system(size: 42, weight: .semibold))
                                    .foregroundStyle(p.couleur)
                            }

                            VStack(spacing: 10) {
                                Text(p.titre)
                                    .font(.title2.weight(.bold))
                                    .multilineTextAlignment(.center)
                                Text(p.description)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 12)
                            }

                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(Array(p.points.enumerated()), id: \.offset) { _, pt in
                                    HStack(alignment: .top, spacing: 12) {
                                        Image(systemName: pt.0)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(p.couleur)
                                            .frame(width: 28, height: 28)
                                            .background(p.couleur.opacity(0.12), in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
                                        Text(pt.1)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                            .padding(18)
                            .kargoGlassCard(cornerRadius: KargoRayon.primaire)
                            .padding(.horizontal, 20)

                            Spacer()
                        }
                        .tag(p.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))

                VStack(spacing: 12) {
                    Button {
                        KargoHaptics.impact(.light)
                        if page < pages.count - 1 {
                            withAnimation(.snappy) { page += 1 }
                        } else {
                            terminer()
                        }
                    } label: {
                        Text(page < pages.count - 1 ? "Continuer" : "Commencer")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 26)
            }
        }
        .interactiveDismissDisabled()
    }

    private func terminer() {
        KargoHaptics.success()
        onboardingDone = true
        dismiss()
    }
}
