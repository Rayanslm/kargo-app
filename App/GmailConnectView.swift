import SwiftUI

struct GmailConnectView: View {
    @Environment(KargoStore.self) private var store

    @State private var oauthClientId: String = GmailOAuthService.shared.clientIdActuel ?? ""
    @State private var texteColle = ""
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
                    Image(systemName: store.gmailConnecte ? "checkmark.shield.fill" : "envelope.badge.shield.half.filled")
                        .font(.title2)
                        .foregroundStyle(store.gmailConnecte ? KargoPalette.emeraude : Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.gmailConnecte ? (store.gmailConnecteLocal ? "Gmail OAuth connecté" : "Gmail connecté (serveur)") : "Non connecté")
                            .font(.headline)
                        if let masked = store.gmailStatus.email_masked {
                            Text(masked)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Import direct OAuth 2.0 PKCE sans mini-PC ou collage d'e-mail")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)

                if store.gmailConnecte {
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

            if !store.gmailConnecteLocal {
                Section {
                    TextField("ID client OAuth iOS Google (…apps.googleusercontent.com)", text: $oauthClientId)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())

                    Button {
                        Task { await connecterOAuth() }
                    } label: {
                        HStack {
                            Label("Se connecter avec Google (OAuth)", systemImage: "person.badge.key.fill")
                                .fontWeight(.semibold)
                            Spacer()
                            if enCours { ProgressView() }
                        }
                    }
                    .disabled(enCours || oauthClientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("Connexion Gmail directe (OAuth 2.0 PKCE)")
                } footer: {
                    Text("Lecture seule (scope gmail.readonly). Aucun secret client embarqué : les jetons sont stockés uniquement dans le Trousseau iOS de cet appareil.")
                }

                Section("Configurer ton ID client iOS (2 min)") {
                    etapeRow(1, "Ouvre console.cloud.google.com › APIs & Services › Identifiants")
                    etapeRow(2, "Active l'API Gmail puis crée un ID client OAuth de type « iOS »")
                    etapeRow(3, "Renseigne l'identifiant de bundle : com.rayanslm.kargo")
                    etapeRow(4, "Colle l'ID client obtenu ci-dessus et touche Se connecter")
                }
            }

            Section {
                TextEditor(text: $texteColle)
                    .frame(minHeight: 100, maxHeight: 180)
                    .font(.footnote)
                    .overlay(alignment: .topLeading) {
                        if texteColle.isEmpty {
                            Text("Colle ici le texte d'un e-mail de confirmation, d'un SMS livreur ou d'un avis de point relais…")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 4)
                                .allowsHitTesting(false)
                        }
                    }

                Button {
                    analyserTexteColle()
                } label: {
                    HStack {
                        Label("Extraire les colis du texte collé", systemImage: "doc.text.magnifyingglass")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
                .disabled(texteColle.trimmingCharacters(in: .whitespacesAndNewlines).count < 6)
            } header: {
                Text("Import rapide sans OAuth (collage manuel)")
            } footer: {
                Text("Analyse 100 % locale : détecte automatiquement les numéros de suivi, transporteurs, codes PIN, points relais et liens livreur en direct.")
            }

            if !store.gmailConnecte && store.serveurPersonnelActive {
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
            oauthClientId = GmailOAuthService.shared.clientIdActuel ?? ""
            store.rafraichirEtatLocal()
            if store.serveurPersonnelActive {
                await store.verifierServeur()
            }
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

    private func connecterOAuth() async {
        enCours = true
        messageErreur = nil
        messageSucces = nil
        defer { enCours = false }
        do {
            try await store.connecterGmailOAuth(clientId: oauthClientId)
            messageSucces = "Gmail OAuth connecté ! Lance une synchronisation pour détecter tes colis."
        } catch {
            messageErreur = error.localizedDescription
        }
    }

    private func analyserTexteColle() {
        messageErreur = nil
        messageSucces = nil
        let found = store.analyserTexteEmailColle(texteColle)
        if found.isEmpty {
            KargoHaptics.warning()
            messageErreur = "Aucun numéro de suivi reconnu dans ce texte."
            return
        }
        candidats = found
        scannedCount = 1
        afficherApercu = true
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
