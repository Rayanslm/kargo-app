import SwiftUI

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
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Informations") {
                    TextField("Nom du colis", text: $nom)
                    TextField("Marchand / boutique", text: $marchand)
                    Picker("Transporteur", selection: $transporteurId) {
                        ForEach(Transporteur.tous) { tr in
                            Text("\(tr.nom) (\(tr.pays))").tag(tr.id)
                        }
                        Text("Autre transporteur").tag("other")
                    }
                }

                Section {
                    TextField("Code de retrait / PIN casier", text: $codeRetrait)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Note ou adresse point relais", text: $noteRelais, axis: .vertical)
                        .lineLimit(2...4)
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
                    Text("Le rappel déclenche une notification locale la veille à 18h (ou le matin même à 9h) avec ton code de retrait.")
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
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
                                rappelRetraitActif: aUneDateLimite && rappelRetraitActif
                            )
                            enSauvegarde = false
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(enSauvegarde || nom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
