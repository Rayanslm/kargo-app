import SwiftUI
import PhotosUI
import UIKit

struct ColisEditSheet: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let colis: Colis

    @State private var nom: String
    @State private var transporteurId: String
    @State private var marchand: String
    @State private var codeRetrait: String
    @State private var noteRelais: String
    @State private var aUneDateLimite: Bool
    @State private var dateLimiteRetrait: Date
    @State private var rappelRetraitActif: Bool
    @State private var estRetour: Bool
    @State private var colisOrigineId: UUID?
    @State private var rappelRetractationActif: Bool
    @State private var statutRetour: StatutRetour
    @State private var aDateLimiteRenvoi: Bool
    @State private var dateLimiteRenvoi: Date
    @State private var aDateEnvoiRetour: Bool
    @State private var dateEnvoiRetour: Date
    @State private var aDateRemboursement: Bool
    @State private var dateRemboursement: Date
    @State private var photoSelection: PhotosPickerItem?
    @State private var preuvePreview: UIImage?
    @State private var enSauvegarde = false

    init(colis: Colis) {
        self.colis = colis
        _nom = State(initialValue: colis.nom)
        _transporteurId = State(initialValue: colis.transporteurId)
        _marchand = State(initialValue: colis.marchand)
        _codeRetrait = State(initialValue: colis.codeRetrait ?? "")
        _noteRelais = State(initialValue: colis.noteRelais ?? "")
        let defDate = colis.dateLimiteRetrait ?? Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
        _aUneDateLimite = State(initialValue: colis.dateLimiteRetrait != nil)
        _dateLimiteRetrait = State(initialValue: defDate)
        _rappelRetraitActif = State(initialValue: colis.rappelRetraitActif)
        _estRetour = State(initialValue: colis.estRetour)
        _colisOrigineId = State(initialValue: colis.colisOrigineId)
        _rappelRetractationActif = State(initialValue: colis.rappelRetractationActif)
        _statutRetour = State(initialValue: colis.statutRetour)
        _aDateLimiteRenvoi = State(initialValue: colis.dateLimiteRenvoi != nil)
        _dateLimiteRenvoi = State(initialValue: colis.dateLimiteRenvoi ?? Date())
        _aDateEnvoiRetour = State(initialValue: colis.dateEnvoiRetour != nil)
        _dateEnvoiRetour = State(initialValue: colis.dateEnvoiRetour ?? Date())
        _aDateRemboursement = State(initialValue: colis.dateRemboursement != nil)
        _dateRemboursement = State(initialValue: colis.dateRemboursement ?? Date())
        _preuvePreview = State(initialValue: PreuveDepotStorage.charger(nomFichier: colis.preuveDepotFichier))
    }

    private var candidatsOrigine: [Colis] {
        store.colis.filter { $0.id != colis.id && !$0.estRetour }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Informations") {
                    TextField("Nom du colis", text: $nom)
                    TextField("Marchand / boutique", text: $marchand)
                    TransporteurPickerRow(
                        selection: $transporteurId,
                        autoriserAuto: false
                    )
                }

                Section {
                    TextField("Code de retrait / PIN casier", text: $codeRetrait)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Nom et adresse complète du point relais", text: $noteRelais, axis: .vertical)
                        .lineLimit(2...4)
                    if colis.coordonneePointRelais != nil && noteRelais.trimmingCharacters(in: .whitespacesAndNewlines) == (colis.noteRelais ?? "") {
                        Label("Point relais géolocalisé avec précision sur la carte", systemImage: "mappin.circle.fill")
                            .font(.caption)
                            .foregroundStyle(KargoPalette.emeraude)
                    }
                    Toggle("Date limite de retrait", isOn: $aUneDateLimite)
                    if aUneDateLimite {
                        DatePicker(
                            "À retirer avant le",
                            selection: $dateLimiteRetrait,
                            displayedComponents: .date
                        )
                        Toggle("Rappel avant retour expéditeur", isOn: $rappelRetraitActif)
                    }
                } header: {
                    Text("Point relais & retrait")
                } footer: {
                    Text("Kargo géocode automatiquement l'adresse du point relais pour l'épingler exactement sur la carte, et envoie un rappel la veille à 18h avec ton code de retrait.")
                }

                Section {
                    Toggle("Colis retour", isOn: $estRetour)
                    if estRetour {
                        Picker("État du retour", selection: $statutRetour) {
                            ForEach(StatutRetour.allCases) { statut in
                                Label(statut.libelle, systemImage: statut.symbole).tag(statut)
                            }
                        }
                        Toggle("Date limite de renvoi", isOn: $aDateLimiteRenvoi)
                        if aDateLimiteRenvoi {
                            DatePicker("À renvoyer avant le", selection: $dateLimiteRenvoi, displayedComponents: .date)
                        }
                        Toggle("Date d’envoi du retour", isOn: $aDateEnvoiRetour)
                        if aDateEnvoiRetour {
                            DatePicker("Envoyé le", selection: $dateEnvoiRetour, displayedComponents: .date)
                        }
                        if statutRetour == .remboursementEnAttente || statutRetour == .rembourse {
                            Toggle("Date du remboursement", isOn: $aDateRemboursement)
                            if aDateRemboursement {
                                DatePicker("Remboursé le", selection: $dateRemboursement, displayedComponents: .date)
                            }
                        }
                        Picker("Colis d'origine", selection: $colisOrigineId) {
                            Text("Aucun").tag(UUID?.none)
                            ForEach(candidatsOrigine) { orig in
                                Text("\(orig.nom) (\(orig.marchand))").tag(UUID?.some(orig.id))
                            }
                        }
                    }

                    if let img = preuvePreview {
                        HStack(spacing: 12) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 64, height: 64)
                                .clipShape(.rect(cornerRadius: KargoRayon.tuile, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Preuve de dépôt")
                                    .font(.subheadline.weight(.semibold))
                                Text("Enregistrée localement")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                store.supprimerPreuveDepot(colisId: colis.id)
                                preuvePreview = nil
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Supprimer la preuve de dépôt")
                        }
                    }

                    PhotosPicker(selection: $photoSelection, matching: .images) {
                        Label(
                            preuvePreview == nil ? "Joindre une preuve de dépôt" : "Remplacer la photo",
                            systemImage: "photo.badge.plus"
                        )
                    }
                } header: {
                    Text("Retour & preuve de dépôt")
                } footer: {
                    Text("Conserve une photo du bordereau ou du ticket de dépôt en point relais.")
                }

                if !estRetour && colis.estDansFenetreRetractation, let limite = colis.dateLimiteRetractation, let jours = colis.joursRestantsRetractation {
                    Section {
                        LabeledContent(
                            "Délai légal (14 j)",
                            value: jours == 0 ? "Dernier jour" : "Encore \(jours) j (\(limite.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated))))"
                        )
                        Toggle("Rappel 2 jours avant la fin", isOn: $rappelRetractationActif)
                    } header: {
                        Text("Rétractation")
                    }
                }

                if colis.statut != .delivered {
                    Section {
                        Button {
                            store.marquerCommeLivre(colis.id)
                            dismiss()
                        } label: {
                            Label("Marquer comme livré", systemImage: "checkmark.seal.fill")
                                .foregroundStyle(KargoPalette.emeraude)
                        }
                    }
                }
            }
            .navigationTitle("Modifier le colis")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: colis.preuveDepotFichier) {
                await store.assurerPreuveLocale(pour: colis.preuveDepotFichier)
                let current = store.colis.first(where: { $0.id == colis.id })
                preuvePreview = PreuveDepotStorage.charger(nomFichier: current?.preuveDepotFichier)
            }
            .onChange(of: store.preuvesRevision) { _, _ in
                let current = store.colis.first(where: { $0.id == colis.id })
                preuvePreview = PreuveDepotStorage.charger(nomFichier: current?.preuveDepotFichier)
            }
            .onChange(of: photoSelection) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        store.enregistrerPreuveDepot(colisId: colis.id, data: data)
                        let updated = store.colis.first(where: { $0.id == colis.id })
                        preuvePreview = PreuveDepotStorage.charger(nomFichier: updated?.preuveDepotFichier)
                    }
                    photoSelection = nil
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            enSauvegarde = true
                            await store.modifierColis(
                                id: colis.id,
                                nom: nom,
                                transporteurId: transporteurId,
                                marchand: marchand,
                                codeRetrait: codeRetrait,
                                noteRelais: noteRelais,
                                dateLimiteRetrait: aUneDateLimite ? dateLimiteRetrait : nil,
                                rappelRetraitActif: aUneDateLimite && rappelRetraitActif,
                                estRetour: estRetour,
                                colisOrigineId: estRetour ? colisOrigineId : nil,
                                rappelRetractationActif: (!estRetour && colis.estDansFenetreRetractation) ? rappelRetractationActif : nil,
                                dateLimiteRenvoi: estRetour && aDateLimiteRenvoi ? dateLimiteRenvoi : nil,
                                dateEnvoiRetour: estRetour && aDateEnvoiRetour ? dateEnvoiRetour : nil,
                                statutRetour: estRetour ? statutRetour : nil,
                                dateRemboursement: estRetour && aDateRemboursement ? dateRemboursement : nil
                            )
                            enSauvegarde = false
                            dismiss()
                        }
                    } label: {
                        if enSauvegarde {
                            ProgressView()
                        } else {
                            Text("Enregistrer").fontWeight(.semibold)
                        }
                    }
                    .disabled(enSauvegarde || nom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
