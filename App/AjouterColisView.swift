import SwiftUI
import UIKit

struct AjouterColisView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var numero = ""
    @State private var nom: String
    @State private var marchand: String
    @State private var transporteurId = "auto"
    @State private var estRetour: Bool
    @State private var colisOrigineId: UUID?
    @State private var afficherScanner = false
    @State private var extractionInfo: String?

    init(
        nomInitial: String = "",
        marchandInitial: String = "",
        estRetourInitial: Bool = false,
        colisOrigineIdInitial: UUID? = nil
    ) {
        _nom = State(initialValue: nomInitial)
        _marchand = State(initialValue: marchandInitial)
        _estRetour = State(initialValue: estRetourInitial)
        _colisOrigineId = State(initialValue: colisOrigineIdInitial)
    }

    private var detecte: Transporteur {
        Transporteur.detecter(numero)
    }

    private var transporteurAffiche: Transporteur {
        transporteurId == "auto" ? detecte : Transporteur.trouver(transporteurId)
    }

    private func appliquerEntreeIntelligente(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            let extrait = Transporteur.extraireDepuisTexteOuURL(trimmed)
            numero = extrait.numero
            if let hint = extrait.transporteurId, hint != "other" {
                transporteurId = hint
                extractionInfo = "Numéro et transporteur extraits du lien (\(Transporteur.trouver(hint).nom))."
            } else {
                extractionInfo = "Numéro extrait du lien."
            }
        } else {
            numero = trimmed
            extractionInfo = nil
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        TextField("Numéro ou lien de suivi", text: $numero)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.body.monospaced())
                            .onChange(of: numero) { _, newValue in
                                if newValue.lowercased().hasPrefix("http://") || newValue.lowercased().hasPrefix("https://") {
                                    appliquerEntreeIntelligente(newValue)
                                }
                            }
                        Button {
                            if let clip = UIPasteboard.general.string {
                                appliquerEntreeIntelligente(clip)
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

                    if let extractionInfo {
                        Label(extractionInfo, systemImage: "wand.and.stars")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }

                    if !numero.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: transporteurAffiche.symbole)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 28, height: 28)
                                .background(Color.accentColor.opacity(0.14), in: .rect(cornerRadius: KargoRayon.tuile, style: .continuous))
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
                    Text("Code ou URL de suivi")
                } footer: {
                    Text("Colle un numéro ou un lien de suivi complet — auto-détection parmi 33 transporteurs.")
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

                Section("Retour (optionnel)") {
                    Toggle("Ce colis est un retour", isOn: $estRetour)
                    if estRetour {
                        let candidats = store.colis.filter { !$0.estRetour }
                        if !candidats.isEmpty {
                            Picker("Colis d'origine", selection: $colisOrigineId) {
                                Text("Aucun").tag(UUID?.none)
                                ForEach(candidats) { orig in
                                    Text("\(orig.nom) (\(orig.marchand))").tag(UUID?.some(orig.id))
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(estRetour ? "Créer un retour" : "Ajouter un colis")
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
                        let retour = estRetour
                        let origine = colisOrigineId
                        dismiss()
                        Task {
                            await store.ajouterColis(
                                numeroRaw: code,
                                nom: titre,
                                marchand: shop,
                                transporteurId: carrier,
                                estRetour: retour,
                                colisOrigineId: origine
                            )
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(Transporteur.normaliser(numero).count < 6)
                }
            }
            .sheet(isPresented: $afficherScanner) {
                BarcodeScannerView { code in
                    appliquerEntreeIntelligente(code)
                }
            }
        }
    }
}
