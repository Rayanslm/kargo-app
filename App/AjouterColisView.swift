import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct AjouterColisView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @FocusState private var champNumeroActif: Bool

    @State private var numero: String
    @State private var nom: String
    @State private var marchand: String
    @State private var transporteurId = "auto"
    @State private var estRetour: Bool
    @State private var colisOrigineId: UUID?
    @State private var afficherScanner = false
    @State private var extractionInfo: String?
    @State private var ajoutEnCours = false
    @State private var messageErreur: String?
    @State private var messageSucces: String?

    init(
        numeroInitial: String = "",
        nomInitial: String = "",
        marchandInitial: String = "",
        estRetourInitial: Bool = false,
        colisOrigineIdInitial: UUID? = nil
    ) {
        _numero = State(initialValue: numeroInitial)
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

    private var estEnModeCaptureOuTest: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("--screenshot-tab")
            || args.contains("--capture-ajouter")
            || args.contains("--ui-testing")
            || args.contains("--uitest")
    }

    private func appliquerEntreeIntelligente(_ raw: String) {
        messageErreur = nil
        messageSucces = nil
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
        } else if trimmed.count > 45 && (trimmed.contains("\n") || trimmed.contains(" ")) {
            // Collage d'un e-mail ou SMS complet : extraction automatique via GmailEmailParser
            let parse = GmailEmailParser.parsePastedText(trimmed)
            if let premier = parse.first {
                numero = premier.tracking_number
                if premier.carrier != "other" { transporteurId = premier.carrier }
                if nom.isEmpty && !premier.title.isEmpty && premier.title != premier.tracking_number { nom = premier.title }
                if marchand.isEmpty && !premier.merchant.isEmpty && premier.merchant != "Boutique" { marchand = premier.merchant }
                extractionInfo = "Numéro extrait du message (\(Transporteur.trouver(premier.carrier).nom))."
            } else {
                let extrait = Transporteur.extraireDepuisTexteOuURL(trimmed)
                numero = extrait.numero
                if let hint = extrait.transporteurId, hint != "other" {
                    transporteurId = hint
                    extractionInfo = "Numéro extrait (\(Transporteur.trouver(hint).nom))."
                } else {
                    extractionInfo = "Numéro extrait du texte."
                }
            }
        } else {
            numero = trimmed
            extractionInfo = nil
        }
    }

    private func validerEtAjouter() {
        guard !ajoutEnCours else { return }
        messageErreur = nil
        messageSucces = nil
        let code = numero
        let titre = nom
        let shop = marchand
        let carrier = transporteurId
        let retour = estRetour
        let origine = colisOrigineId

        ajoutEnCours = true
        champNumeroActif = false

        Task {
            let resultat = await store.ajouterColis(
                numeroRaw: code,
                nom: titre,
                marchand: shop,
                transporteurId: carrier,
                estRetour: retour,
                colisOrigineId: origine
            )
            ajoutEnCours = false
            switch resultat {
            case .ajoute:
                messageSucces = "Colis ajouté au suivi !"
                try? await Task.sleep(for: .milliseconds(450))
                dismiss()
            case .doublon(let existantNom):
                messageErreur = "Ce numéro est déjà suivi sous « \(existantNom) »."
            case .invalide:
                messageErreur = "Saisis un numéro de suivi valide (6 caractères minimum)."
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 8) {
                        TextField("Numéro ou lien de suivi", text: $numero)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.body.monospaced())
                            .focused($champNumeroActif)
                            .submitLabel(.done)
                            .onSubmit {
                                if Transporteur.normaliser(numero).count >= 6 {
                                    validerEtAjouter()
                                }
                            }
                            .onChange(of: numero) { _, newValue in
                                messageErreur = nil
                                messageSucces = nil
                                if newValue.lowercased().hasPrefix("http://") || newValue.lowercased().hasPrefix("https://") {
                                    appliquerEntreeIntelligente(newValue)
                                }
                            }

                        PasteButton(payloadType: String.self) { strings in
                            if let first = strings.first {
                                Task { @MainActor in
                                    appliquerEntreeIntelligente(first)
                                }
                            }
                        }
                        .labelStyle(.iconOnly)
                        .buttonBorderShape(.capsule)
                        .tint(KargoPalette.accent)
                        .accessibilityLabel("Coller")

                        Button {
                            afficherScanner = true
                        } label: {
                            Image(systemName: "barcode.viewfinder")
                                .font(.body.weight(.medium))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Scanner")
                    }

                    if let extractionInfo {
                        Label(extractionInfo, systemImage: "wand.and.stars")
                            .font(.caption)
                            .foregroundStyle(KargoPalette.accent)
                    }

                    if let messageErreur {
                        Label(messageErreur, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KargoPalette.ambre)
                    }

                    if let messageSucces {
                        Label(messageSucces, systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KargoPalette.emeraude)
                    }

                    if ajoutEnCours {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Ajout et recherche du suivi…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !numero.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        HStack(spacing: 12) {
                            KargoCarrierMonogram(
                                transporteur: transporteurAffiche,
                                taille: 38
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(transporteurId == "auto" ? "Détecté : \(detecte.nom)" : transporteurAffiche.nom)
                                    .font(.subheadline.weight(.semibold))
                                Text(transporteurAffiche.pays)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(transporteurId == "auto" ? "Auto" : "Manuel")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(KargoPalette.accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(KargoPalette.accent.opacity(0.12), in: .capsule)
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text("Code ou URL de suivi")
                } footer: {
                    Text("Colle un numéro, un lien de suivi ou directement un e-mail/SMS — auto-détection parmi \(Transporteur.tous.count) transporteurs.")
                }

                Section("Détails (optionnels)") {
                    TextField("Nom du colis (ex. AirPods, Veste Nike)", text: $nom)
                    TextField("Boutique / marchand (ex. Amazon, Vinted)", text: $marchand)
                    TransporteurPickerRow(
                        selection: $transporteurId,
                        autoriserAuto: true,
                        detecteAuto: numero.count >= 8 ? Transporteur.detecter(numero) : nil
                    )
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
            .interactiveDismissDisabled(ajoutEnCours)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                        .disabled(ajoutEnCours)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if ajoutEnCours {
                        ProgressView()
                    } else {
                        Button("Ajouter") {
                            validerEtAjouter()
                        }
                        .fontWeight(.semibold)
                        .disabled(Transporteur.normaliser(numero).count < 6)
                    }
                }
            }
            .sheet(isPresented: $afficherScanner) {
                BarcodeScannerView { code in
                    appliquerEntreeIntelligente(code)
                }
            }
            .task {
                if !numero.isEmpty {
                    appliquerEntreeIntelligente(numero)
                }
                guard !estEnModeCaptureOuTest else { return }
                try? await Task.sleep(for: .milliseconds(350))
                champNumeroActif = true
            }
        }
    }
}
