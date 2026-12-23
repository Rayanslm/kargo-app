import SwiftUI

struct TVPairingView: View {
    @ObservedObject var store: TVStore

    var body: some View {
        ZStack {
            TVBackdrop()

            HStack(spacing: 80) {
                // Colonne gauche : QR code sans adresse serveur (kargo://pair?id=...)
                VStack(spacing: 24) {
                    if let qr = store.pairingQRString {
                        TVQRCodeView(payload: qr, size: 320)
                    } else {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(TVPalette.surfaceElevated)
                            .frame(width: 360, height: 360)
                            .overlay {
                                if store.isPairingInProgress {
                                    ProgressView().scaleEffect(1.5)
                                } else {
                                    Image(systemName: "qrcode")
                                        .font(.largeTitle)
                                        .foregroundStyle(.secondary)
                                }
                            }
                    }

                    Text("Accès lecture seule · Valide 5 min")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Colonne droite : code 6 chiffres + instructions
                VStack(alignment: .leading, spacing: 28) {
                    Text("Connecter cet Apple TV à Kargo")
                        .font(.title3)
                        .fontWeight(.semibold)

                    Text("Scanne avec ton iPhone, ou va dans Kargo › Réglages › Apple TV et saisis ce code.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let code = store.pairingCode {
                        Text(code)
                            .font(.largeTitle)
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .padding(.horizontal, 36)
                            .padding(.vertical, 20)
                            .background(TVPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    if let status = store.pairingStatusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 24) {
                        Button("Nouveau code") {
                            store.startPairing()
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Voir des données d'exemple") {
                            store.enableDemoMode(withSampleToast: false)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: 820, alignment: .leading)
            }
            .padding(.horizontal, 80)
            .padding(.vertical, 60)
        }
        .onAppear {
            if store.pairingCode == nil && !store.isPairingInProgress && !store.isDemoMode {
                store.startPairing()
            }
        }
    }
}
