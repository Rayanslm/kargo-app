import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreLocation
import UIKit

struct GuichetPassView: View {
    let colis: Colis

    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmerRetrait = false

    enum FormatCode: String, CaseIterable, Identifiable {
        case qr = "QR Code"
        case barcode = "Code-barres"
        var id: String { rawValue }
    }

    @State private var format: FormatCode = .qr
    @State private var luminositeInitiale: CGFloat?
    @State private var codeCopie = false

    private static let ciContext = CIContext()

    private var pinNet: String? {
        let p = colis.codeRetrait?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return p.isEmpty ? nil : p
    }

    private var valeurCode: String {
        pinNet ?? colis.numeroSuivi
    }

    private var estPin: Bool {
        pinNet != nil
    }

    private var adresseAffichee: String {
        if let relais = colis.noteRelais?.trimmingCharacters(in: .whitespacesAndNewlines), !relais.isEmpty {
            return relais
        }
        return colis.lieuExactAffiche
    }

    private var urgenceDeadline: Bool {
        guard let d = colis.dateLimiteRetrait else { return false }
        return d.timeIntervalSinceNow <= 48 * 3600
    }

    var body: some View {
        NavigationStack {
            ZStack {
                KargoGlassBackground()

                ScrollView {
                    VStack(spacing: 18) {
                        // En-tête colis
                        VStack(spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: colis.transporteur.symbole)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(colis.statut.couleur)
                                Text(colis.transporteur.nom)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(colis.statut.couleur.opacity(0.14), in: .capsule)

                            Text(colis.nom)
                                .font(.title2.weight(.semibold))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)

                            if !colis.marchand.isEmpty && colis.marchand != colis.transporteur.nom {
                                Text(colis.marchand)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.top, 4)

                        // Sélecteur QR / Code-barres
                        Picker("Format", selection: $format) {
                            ForEach(FormatCode.allCases) { f in
                                Text(f.rawValue).tag(f)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 4)

                        // Carte blanche haute lisibilité pour scanner optique/laser
                        VStack(spacing: 14) {
                            if let img = genererCode(valeur: valeurCode, format: format) {
                                Image(uiImage: img)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(
                                        maxWidth: format == .qr ? 220 : .infinity,
                                        maxHeight: format == .qr ? 220 : 120
                                    )
                                    .padding(format == .qr ? 12 : 16)
                                    .accessibilityLabel(format == .qr ? "QR code de retrait" : "Code-barres Code 128")
                            } else {
                                ContentUnavailableView(
                                    "Code indisponible",
                                    systemImage: "qrcode",
                                    description: Text("Impossible de générer le code hors-ligne pour cette valeur.")
                                )
                                .frame(height: 160)
                            }

                            Divider()

                            // Code PIN / numéro en grand, copiable en 1 tap
                            Button {
                                UIPasteboard.general.string = valeurCode
                                codeCopie = true
                                KargoHaptics.success()
                                UIAccessibility.post(notification: .announcement, argument: estPin ? "Code de retrait copié" : "Numéro de suivi copié")
                                Task {
                                    try? await Task.sleep(for: .seconds(1.6))
                                    codeCopie = false
                                }
                            } label: {
                                VStack(spacing: 4) {
                                    Text(estPin ? "CODE DE RETRAIT" : "NUMÉRO DE SUIVI")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.black.opacity(0.62))
                                        .tracking(0.6)
                                    HStack(spacing: 8) {
                                        Text(valeurCode)
                                            .font(estPin ? .system(size: 32, weight: .bold, design: .monospaced) : .title3.weight(.bold).monospaced())
                                            .foregroundStyle(.black)
                                            .multilineTextAlignment(.center)
                                            .minimumScaleFactor(0.65)
                                            .lineLimit(1)
                                        Image(systemName: codeCopie ? "checkmark.circle.fill" : "doc.on.doc")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(codeCopie ? KargoPalette.emeraude : Color.black.opacity(0.55))
                                            .contentTransition(.symbolEffect(.replace))
                                    }
                                    Text(codeCopie ? "Copié dans le presse-papiers" : "Touche pour copier")
                                        .font(.caption2)
                                        .foregroundStyle(codeCopie ? KargoPalette.emeraude : Color.black.opacity(0.6))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(20)
                        .environment(\.colorScheme, .light)
                        .background(Color.white, in: .rect(cornerRadius: KargoRayon.primaire, style: .continuous))
                        .shadow(color: .black.opacity(0.08), radius: 14, y: 6)

                        // Infos point relais & date limite
                        if !adresseAffichee.isEmpty || colis.dateLimiteRetrait != nil {
                            VStack(alignment: .leading, spacing: 12) {
                                if !adresseAffichee.isEmpty {
                                    HStack(alignment: .top, spacing: 10) {
                                        Image(systemName: "mappin.and.ellipse")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(KargoPalette.accent)
                                            .padding(.top, 2)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Point relais")
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(.secondary)
                                            Text(adresseAffichee)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                        }
                                        Spacer()
                                    }
                                }

                                if let deadline = colis.dateLimiteRetrait {
                                    HStack(alignment: .top, spacing: 10) {
                                        Image(systemName: "calendar.badge.clock")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(urgenceDeadline ? KargoPalette.ambre : .secondary)
                                            .padding(.top, 2)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Date limite de retrait")
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(.secondary)
                                            Text(deadline.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide).day().month(.wide)))
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(urgenceDeadline ? KargoPalette.ambre : .primary)
                                        }
                                        Spacer()
                                    }
                                }
                            }
                            .padding(16)
                            .kargoGlassCard(cornerRadius: KargoRayon.secondaire)
                        }

                        if colis.estEnPointRelais || colis.aUnCodeRetrait {
                            Button {
                                confirmerRetrait = true
                            } label: {
                                Label("J’ai récupéré mon colis", systemImage: "checkmark.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.glassProminent)
                            .buttonBorderShape(.capsule)
                            .tint(KargoPalette.emeraude)
                            .confirmationDialog("Confirmer le retrait ?", isPresented: $confirmerRetrait, titleVisibility: .visible) {
                                Button("Oui, j’ai récupéré mon colis") {
                                    store.marquerCommeRetire(colis.id)
                                    dismiss()
                                }
                                Button("Annuler", role: .cancel) {}
                            } message: {
                                Text("Le colis sera marqué comme retiré et déplacé dans les archives.")
                            }
                        }

                        // Bouton Itinéraire Plans
                        if colis.coordonneeActuelle != nil || !adresseAffichee.isEmpty {
                            Button {
                                ouvrirItinerairePlans()
                            } label: {
                                Label("Itinéraire Plans", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.glassProminent)
                            .buttonBorderShape(.capsule)
                        }

                        HStack(spacing: 6) {
                            Image(systemName: "sun.max.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("Luminosité augmentée temporairement · 100 % hors-ligne")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.bottom, 12)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 20)
                }
            }
            .navigationTitle("Présenter au guichet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
        .onAppear {
            augmenterLuminosite()
        }
        .onDisappear {
            restaurerLuminosite()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                augmenterLuminosite()
            } else {
                restaurerLuminosite()
            }
        }
    }

    private var ecranActif: UIScreen? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?.screen
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first?.screen
    }

    private func augmenterLuminosite() {
        guard let screen = ecranActif else { return }
        if luminositeInitiale == nil {
            luminositeInitiale = screen.brightness
        }
        screen.brightness = 1.0
    }

    private func restaurerLuminosite() {
        guard let initial = luminositeInitiale, let screen = ecranActif else { return }
        screen.brightness = initial
        luminositeInitiale = nil
    }

    private func ouvrirItinerairePlans() {
        if let coord = colis.coordonneeActuelle {
            KargoLocationManager.ouvrirDansPlans(coord: coord, nom: adresseAffichee, mode: .pied)
        } else if let encoded = adresseAffichee.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let url = URL(string: "https://maps.apple.com/?daddr=\(encoded)&dirflg=w") {
            KargoHaptics.impact(.light)
            UIApplication.shared.open(url)
        }
    }

    private func genererCode(valeur: String, format: FormatCode) -> UIImage? {
        let propre = valeur.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { return nil }
        guard let data = propre.data(using: .utf8) else { return nil }

        let outputImage: CIImage?
        switch format {
        case .qr:
            let filter = CIFilter.qrCodeGenerator()
            filter.message = data
            filter.correctionLevel = "M"
            outputImage = filter.outputImage
        case .barcode:
            let filter = CIFilter.code128BarcodeGenerator()
            filter.message = propre.data(using: .ascii) ?? data
            filter.quietSpace = 10
            outputImage = filter.outputImage
        }

        guard let ci = outputImage else { return nil }
        let scaleX: CGFloat = format == .qr ? 12 : 4
        let scaleY: CGFloat = format == .qr ? 12 : 4
        let scaled = ci.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        guard let cg = Self.ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
