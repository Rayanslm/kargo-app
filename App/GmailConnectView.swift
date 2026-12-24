import SwiftUI

struct GmailConnectView: View {
    @Environment(KargoStore.self) private var store

    @State private var email = ""
    @State private var appPassword = ""
    @State private var enCours = false
    @State private var messageErreur: String?
    @State private var messageSucces: String?
    @State private var candidats: [GmailParcelDTO] = []
    @State private var scannedCount = 0
    @State private var afficherApercu = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: store.gmailStatus.connected ? "checkmark.shield.fill" : "envelope.badge.shield.half.filled")
                        .font(.title2)
                        .foregroundStyle(store.gmailStatus.connected ? KargoPalette.emeraude : Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.gmailStatus.connected ? "Gmail connecté" : "Non connecté")
                            .font(.headline)
                        if let masked = store.gmailStatus.email_masked {
                            Text(masked)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Import automatique des e-mails de livraison")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)

                if store.gmailStatus.connected {
                    if let last = store.gmailStatus.last_sync {
                        LabeledContent("Dernière synchro", value: String(last.prefix(16)).replacingOccurrences(of: "T", with: " "))
                    }
                    LabeledContent("Colis détectés", value: "\(store.gmailStatus.found_count)")

                    Button {
                        Task { await synchroniser() }
                    } label: {
                        HStack {
                            Label("Synchroniser maintenant", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if enCours || store.enSyncGmail {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(enCours || store.enSyncGmail)

                    Button(role: .destructive) {
                        Task { await deconnecter() }
                    } label: {
                        Label("Déconnecter Gmail", systemImage: "xmark.circle")
                    }
                    .disabled(enCours)
                }
            } header: {
                Text("Statut")
            }

            if !store.gmailStatus.connected && !store.serveurPersonnelActive {
                Section {
                    Label("La connexion Gmail OAuth directe sera ajoutée dans une prochaine étape de Kargo 2.0.", systemImage: "info.circle")
                        .font(.subheadline)
                    Text("Le mode local n'envoie aucune donnée au mini-PC. Pour réutiliser temporairement l'import IMAP de Kargo 1.x, active le serveur personnel dans Réglages.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Gmail en mode local")
                }
            }

            if !store.gmailStatus.connected && store.serveurPersonnelActive {
                Section {
                    TextField("Adresse Gmail (ex. prenom@gmail.com)", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Mot de passe d'application (16 car.)", text: $appPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        Task { await connecter() }
                    } label: {
                        HStack {
                            Text("Tester et connecter")
                                .fontWeight(.semibold)
                            Spacer()
                            if enCours { ProgressView() }
                        }
                    }
                    .disabled(enCours || email.isEmpty || appPassword.count < 8)
                } header: {
                    Text("Connexion IMAP chiffrée")
                } footer: {
                    Text("Ton mot de passe est chiffré (Fernet) sur ton mini-PC et n'est jamais écrit dans les logs. Utilise un mot de passe d'application Google, jamais ton mot de passe habituel.")
                }

                Section("Comment obtenir un mot de passe d'application ?") {
                    etapeRow(1, "Ouvre myaccount.google.com › Sécurité")
                    etapeRow(2, "Active la Validation en deux étapes si ce n'est pas fait")
                    etapeRow(3, "Cherche « Mots de passe des applications »")
                    etapeRow(4, "Crée-en un nommé « Kargo » et colle les 16 lettres ci-dessus")
                }
            }

            if let messageErreur {
                Section {
                    Label(messageErreur, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(KargoPalette.carmin)
                        .font(.subheadline)
                }
            }
            if let messageSucces {
                Section {
                    Label(messageSucces, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(KargoPalette.emeraude)
                        .font(.subheadline)
                }
            }
        }
        .navigationTitle("Gmail")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.verifierServeur()
        }
        .sheet(isPresented: $afficherApercu) {
            GmailImportPreviewSheet(candidats: candidats, scannedCount: scannedCount) { importedCount in
                messageSucces = importedCount > 0 ? "\(importedCount) colis importé(s) et actualisé(s)." : "Aucun nouveau colis importé."
            }
        }
    }

    private func etapeRow(_ num: Int, _ texte: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(num)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: .circle)
            Text(texte)
                .font(.subheadline)
        }
        .padding(.vertical, 2)
    }

    private func connecter() async {
        enCours = true
        messageErreur = nil
        messageSucces = nil
        defer { enCours = false }
        do {
            try await store.connecterGmail(email: email, appPassword: appPassword)
            appPassword = ""
            messageSucces = "Boîte Gmail connectée ! Lance une synchronisation pour importer tes colis."
        } catch {
            messageErreur = error.localizedDescription
        }
    }

    private func synchroniser() async {
        enCours = true
        messageErreur = nil
        messageSucces = nil
        defer { enCours = false }
        do {
            let scan = try await store.analyserGmail(days: 45)
            candidats = scan.parcels
            scannedCount = scan.scanned
            afficherApercu = true
        } catch {
            messageErreur = error.localizedDescription
        }
    }

    private func deconnecter() async {
        enCours = true
        messageErreur = nil
        messageSucces = nil
        defer { enCours = false }
        do {
            try await store.deconnecterGmail()
            messageSucces = "Compte Gmail déconnecté."
        } catch {
            messageErreur = error.localizedDescription
        }
    }
}
