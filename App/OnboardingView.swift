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
            titre: "Suivi local & livreur en direct",
            description: "Suis \(Transporteur.tous.count) transporteurs directement sur ton iPhone ou iPad, sans mini-PC, avec carte précise et accès rapide au livreur.",
            points: [
                ("shippingbox.fill", "Moteur local autonome pour Colissimo, Chronopost, Mondial Relay, UPS, DHL, Cainiao…"),
                ("location.fill.viewfinder", "Suivi livreur en direct, trajet géocodé localement et itinéraire Plans en 1 tap"),
                ("barcode.viewfinder", "Tri intelligent par priorité, scan code-barres/QR et collage instantané"),
            ]
        ),
        EtapeIntro(
            id: 1,
            icone: "envelope.badge.fill",
            couleur: KargoPalette.emeraude,
            titre: "Gmail & codes de retrait auto",
            description: "Connecte Gmail directement en OAuth 2.0 PKCE (lecture seule) ou colle simplement un e-mail ou SMS pour extraire tes colis localement.",
            points: [
                ("lock.open.fill", "Codes PIN et casiers détectés (Mondial Relay, Vinted Go, Amazon)"),
                ("calendar.badge.clock", "Dates limites de retrait, mode guichet QR/code-barres et rappels"),
                ("mappin.and.ellipse", "Adresses de point relais épinglées automatiquement sur la carte"),
            ]
        ),
        EtapeIntro(
            id: 2,
            icone: "sparkles",
            couleur: KargoPalette.indigo,
            titre: "IA locale, widgets & confidentialité",
            description: "Prédictions de livraison hors ligne, Dynamic Island, preuves photo et sauvegarde portable respectant ta vie privée.",
            points: [
                ("sparkles", "Moteur IA local calibré sur ton historique (Gemini facultatif via Trousseau)"),
                ("platter.filled.top.iphone", "Live Activities, widgets Liquid Glass et masquage du PIN sur écran verrouillé"),
                ("externaldrive.badge.checkmark", "100 % privé sur l'appareil, export portable v2 et iCloud facultatif"),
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
                            .foregroundStyle(KargoPalette.encreInverse)
                            .frame(width: 28, height: 28)
                            .background(KargoPalette.accent, in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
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
                    .buttonBorderShape(.capsule)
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
