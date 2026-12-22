import SwiftUI
import UIKit

struct AjouterColisView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var numero = ""
    @State private var nom = ""
    @State private var marchand = ""
    @State private var transporteurId = "auto"
    @State private var afficherScanner = false

    private var detecte: Transporteur {
        Transporteur.detecter(numero)
    }

    private var transporteurAffiche: Transporteur {
        transporteurId == "auto" ? detecte : Transporteur.trouver(transporteurId)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        TextField("Numéro de suivi", text: $numero)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.body.monospaced())
                        Button {
                            if let clip = UIPasteboard.general.string {
                                numero = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Coller")

                        Button {
                            afficherScanner = true
                        } label: {
                            Image(systemName: "barcode.viewfinder")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Scanner")
                    }

                    if !numero.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: transporteurAffiche.symbole)
                                .foregroundStyle(KargoPalette.cobalt)
                                .frame(width: 28, height: 28)
                                .background(KargoPalette.cobalt.opacity(0.14), in: .rect(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(transporteurId == "auto" ? "Détecté : \(detecte.nom)" : transporteurAffiche.nom)
                                    .font(.subheadline.weight(.semibold))
                                Text(transporteurAffiche.pays)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Code de suivi")
                } footer: {
                    Text("Auto-détection parmi 33 transporteurs (Colissimo, Chronopost, Mondial Relay, UPS, FedEx, DHL, Cainiao, Vinted Go, Amazon, etc.).")
                }

                Section("Détails (optionnels)") {
                    TextField("Nom du colis (ex. AirPods, Veste Nike)", text: $nom)
                    TextField("Boutique / marchand (ex. Amazon, Vinted)", text: $marchand)
                    Picker("Transporteur", selection: $transporteurId) {
                        Text("Détection automatique").tag("auto")
                        ForEach(Transporteur.tous) { tr in
                            Text("\(tr.nom) (\(tr.pays))").tag(tr.id)
                        }
                    }
                }
            }
            .navigationTitle("Ajouter un colis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        let code = numero
                        let titre = nom
                        let shop = marchand
                        let carrier = transporteurId
                        dismiss()
                        Task {
                            await store.ajouterColis(
                                numeroRaw: code,
                                nom: titre,
                                marchand: shop,
                                transporteurId: carrier
                            )
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(Transporteur.normaliser(numero).count < 6)
                }
            }
            .sheet(isPresented: $afficherScanner) {
                BarcodeScannerView { code in
                    numero = code
                }
            }
        }
    }
}
