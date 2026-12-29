import SwiftUI
import AppIntents

struct GmailConnectView: View {
    @Environment(KargoStore.self) private var store

    private enum ModeConnexion: String, CaseIterable, Identifiable {
        case direct = "Direct"
        case oauth = "OAuth"
        case manuel = "Raccourci"

        var id: String { rawValue }
    }

    @State private var mode: ModeConnexion = .direct
    @State private var joursScan: Int = 45

    // Connexion Gmail directe (IMAPS natif, sans Google Cloud)
    @State private var imapEmail: String = GmailIMAPService.shared.emailActuel ?? ""
    @State private var imapAppPassword = ""
    @State private var afficherMotDePasse = false
    @State private var afficherGoogleAppPasswords = false

    // Connexion OAuth 2.0 PKCE (alternative conservée)
    @State private var oauthClientId: String = GmailOAuthService.shared.clientIdActuel ?? ""

    // Collage manuel & Raccourcis iOS
    @State private var texteColle = ""

    // Serveur mini-PC hérité (si activé)
    @State private var serverEmail = ""
    @State private var serverAppPassword = ""

    // États d'action
    @State private var enCours = false
    @State private var messageErreur: String?
    @State private var messageSucces: String?
    @State private var candidats: [GmailParcelDTO] = []
    @State private var scannedCount = 0
    @State private var afficherApercu = false

    private var motDePasseNettoyeCount: Int {
        GmailIMAPService.normaliserMotDePasseApplication(imapAppPassword).count
    }

    var body: some View {
        Form {
            sectionStatut

            if !store.gmailConnecteLocal {
                Section {
                    Picker("Méthode", selection: $mode) {
                        ForEach(ModeConnexion.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Méthode de connexion")
                }

                switch mode {
                case .direct:
                    sectionsConnexionIMAPDirecte
                case .oauth:
                    sectionsConnexionOAuthPKCE
                case .manuel:
                    sectionsCollageEtRaccourcis
                }
            } else {
                // Même une fois connecté, le collage rapide et les Raccourcis restent toujours accessibles
                sectionsCollageEtRaccourcis
            }

            if !store.gmailConnecte && store.serveurPersonnelActive {
                Section {
                    TextField("Adresse Gmail (ex. prenom@gmail.com)", text: $serverEmail)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Mot de passe d'application (16 car.)", text: $serverAppPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        Task { await connecterServeurMiniPC() }
                    } label: {
                        HStack {
                            Text("Tester et connecter (mini-PC)")
                                .fontWeight(.semibold)
                            Spacer()
                            if enCours { ProgressView() }
                        }
                    }
                    .disabled(enCours || serverEmail.isEmpty || serverAppPassword.count < 8)
                } header: {
                    Text("Connexion IMAP via mini-PC (hérité)")
                } footer: {
                    Text("Option héritée uniquement si tu souhaites que ton mini-PC surveille aussi Gmail.")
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
        .kargoMargeBasTabBar()
        .navigationTitle("Gmail")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            imapEmail = GmailIMAPService.shared.emailActuel ?? imapEmail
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
        .sheet(isPresented: $afficherGoogleAppPasswords) {
            SafariView(url: GmailIMAPService.appPasswordsURL)
                .ignoresSafeArea()
        }
    }

    // MARK: - Section Statut

    @ViewBuilder
    private var sectionStatut: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: store.gmailConnecte ? "checkmark.shield.fill" : "envelope.badge.shield.half.filled")
                    .font(.title2)
                    .foregroundStyle(store.gmailConnecte ? KargoPalette.emeraude : KargoPalette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.gmailConnecte ? store.gmailModeConnexionLibelle : "Non connecté")
                        .font(.headline)
                    if let masked = store.gmailStatus.email_masked {
                        Text(masked)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Connexion Gmail directe intégrée (sans Google Cloud) · lecture seule")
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

                Picker("Période analysée", selection: $joursScan) {
                    Text("30 jours").tag(30)
                    Text("45 jours").tag(45)
                    Text("90 jours").tag(90)
                }

                Button {
                    Task { await synchroniser() }
                } label: {
                    HStack {
                        Label("Scanner mes e-mails", systemImage: "arrow.triangle.2.circlepath")
                            .fontWeight(.semibold)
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
    }

    // MARK: - Mode 1 : Connexion Gmail directe (IMAPS TLS sans Google Cloud)

    @ViewBuilder
    private var sectionsConnexionIMAPDirecte: some View {
        Section {
            TextField("Adresse Gmail (ex. prenom@gmail.com)", text: $imapEmail)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            HStack(spacing: 8) {
                if afficherMotDePasse {
                    TextField("Mot de passe d'application (16 lettres)", text: $imapAppPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline.monospaced())
                } else {
                    SecureField("Mot de passe d'application (16 lettres)", text: $imapAppPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline.monospaced())
                }
                Button {
                    afficherMotDePasse.toggle()
                } label: {
                    Image(systemName: afficherMotDePasse ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(afficherMotDePasse ? "Masquer" : "Afficher")
            }

            if !imapAppPassword.isEmpty {
                HStack {
                    Image(systemName: motDePasseNettoyeCount == 16 ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(motDePasseNettoyeCount == 16 ? KargoPalette.emeraude : .secondary)
                    Text(
                        motDePasseNettoyeCount == 16
                            ? "16 caractères détectés (espaces nettoyés automatiquement)"
                            : "\(motDePasseNettoyeCount) / 16 caractères (les espaces sont ignorés)"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Button {
                afficherGoogleAppPasswords = true
            } label: {
                HStack {
                    Label("Créer un mot de passe d'application Google", systemImage: "key.viewfinder")
                    Spacer()
                    Image(systemName: "safari")
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                Task { await connecterIMAPDirect() }
            } label: {
                HStack {
                    Label("Tester et connecter Gmail", systemImage: "checkmark.seal.fill")
                        .fontWeight(.semibold)
                    Spacer()
                    if enCours { ProgressView() }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(enCours || imapEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || motDePasseNettoyeCount < 8)
        } header: {
            Text("Connexion Gmail directe (sans Google Cloud)")
        } footer: {
            Text("Connexion IMAPS TLS directe (imap.gmail.com:993) en lecture seule : zéro projet Google Cloud, aucune expiration à 7 jours, ne marque jamais tes e-mails comme lus. Stocké dans le Trousseau iOS sans toucher à tes clés 17TRACK ou Gemini.")
        }

        Section("Comment générer le code en 30 secondes") {
            etapeRow(1, "Touche « Créer un mot de passe d'application Google » ci-dessus (Validation en 2 étapes requise)")
            etapeRow(2, "Saisis le nom « Kargo » puis copie le code de 16 lettres généré")
            etapeRow(3, "Colle-le dans le champ ci-dessus et touche « Tester et connecter Gmail »")
        }
    }

    // MARK: - Mode 2 : OAuth 2.0 PKCE (alternative conservée)

    @ViewBuilder
    private var sectionsConnexionOAuthPKCE: some View {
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
            Text("Alternative : Gmail OAuth 2.0 PKCE")
        } footer: {
            Text("Lecture seule (scope gmail.readonly). Nécessite un ID client OAuth iOS configuré sur Google Cloud Console.")
        }

        Section("Configurer un ID client iOS (optionnel)") {
            etapeRow(1, "Ouvre console.cloud.google.com › APIs & Services › Identifiants")
            etapeRow(2, "Active l'API Gmail puis crée un ID client OAuth de type « iOS »")
            etapeRow(3, "Renseigne l'identifiant de bundle : com.rayanslm.kargo")
            etapeRow(4, "Colle l'ID client obtenu ci-dessus et touche Se connecter")
        }
    }

    // MARK: - Mode 3 : Collage manuel & Raccourcis iOS (kargo://import-email)

    @ViewBuilder
    private var sectionsCollageEtRaccourcis: some View {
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
            Text("Import rapide (collage d'e-mail ou SMS)")
        } footer: {
            Text("Analyse 100 % locale : détecte automatiquement les numéros de suivi, transporteurs, codes PIN, points relais, liens live et photos POD.")
        }

        Section {
            SiriTipView(intent: ImporterEmailColisIntent())
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))

            Button {
                UIPasteboard.general.string = "kargo://import-email"
                KargoHaptics.success()
                messageSucces = "Lien kargo://import-email copié ! Utilise-le dans l'app Raccourcis iOS."
            } label: {
                HStack {
                    Label("Copier le lien Raccourci (kargo://import-email)", systemImage: "link.badge.plus")
                    Spacer()
                    Image(systemName: "doc.on.doc")
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Import 1-tap depuis Apple Mail / Gmail (Raccourcis iOS)")
        } footer: {
            Text("Dans l'app Raccourcis, utilise l'action « Importer un e-mail de livraison » ou ouvre kargo://import-email?text=… (sans paramètre, Kargo analyse le presse-papiers).")
        }
    }

    // MARK: - Helpers & Actions

    private func etapeRow(_ num: Int, _ texte: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(num)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(KargoPalette.encreInverse)
                .frame(width: 22, height: 22)
                .background(KargoPalette.accent, in: .circle)
            Text(texte)
                .font(.subheadline)
        }
        .padding(.vertical, 2)
    }

    private func connecterIMAPDirect() async {
        enCours = true
        messageErreur = nil
        messageSucces = nil
        defer { enCours = false }
        do {
            try await store.connecterGmailIMAP(email: imapEmail, appPassword: imapAppPassword)
            imapAppPassword = ""
            messageSucces = "Gmail connecté en direct ! Lancement de la première analyse…"
            let scan = try await store.analyserGmail(days: joursScan)
            candidats = scan.parcels
            scannedCount = scan.scanned
            afficherApercu = true
        } catch {
            KargoHaptics.error()
            messageErreur = error.localizedDescription
        }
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
            KargoHaptics.error()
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

    private func connecterServeurMiniPC() async {
        enCours = true
        messageErreur = nil
        messageSucces = nil
        defer { enCours = false }
        do {
            try await store.connecterGmail(email: serverEmail, appPassword: serverAppPassword)
            serverAppPassword = ""
            messageSucces = "Boîte Gmail connectée via mini-PC !"
        } catch {
            KargoHaptics.error()
            messageErreur = error.localizedDescription
        }
    }

    private func synchroniser() async {
        enCours = true
        messageErreur = nil
        messageSucces = nil
        defer { enCours = false }
        do {
            let scan = try await store.analyserGmail(days: joursScan)
            candidats = scan.parcels
            scannedCount = scan.scanned
            afficherApercu = true
        } catch {
            KargoHaptics.error()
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
            messageSucces = "Compte Gmail déconnecté. Tes clés 17TRACK et Gemini sont conservées."
        } catch {
            KargoHaptics.error()
            messageErreur = error.localizedDescription
        }
    }
}
