import SwiftUI
import UniformTypeIdentifiers
import AppIntents
import LocalAuthentication

struct ReglagesView: View {
    @Environment(KargoStore.self) private var store
    @AppStorage(NotificationsManager.enabledKey) private var notifsActives = true
    @AppStorage(KargoReglagesPartages.masquerPinVerrouilleKey) private var masquerPinVerrouille = true
    @AppStorage(KargoReglagesPartages.liveActivityAutoJourKey) private var liveActivityAutoJour = true
    @AppStorage(KargoReglagesPartages.syncGmailAutoKey) private var syncGmailAuto = true
    @AppStorage(KargoReglagesPartages.heroApercuColisActifsKey) private var heroApercuColisActifs = true
    @AppStorage(KargoApparence.key) private var apparenceRaw = KargoApparence.systeme.rawValue
    @AppStorage("kargo_app_lock_face_id_v1") private var verrouillageFaceID = false
    @AppStorage("kargo_rappels_proximite_v1") private var rappelsProximite = false
    @AppStorage("kargo_alertes_blocage_v1") private var alertesBlocage = true

    @State private var liveManager = LiveActivityManager.shared

    private var versionComplete: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Synchronisation Gmail") {
                    NavigationLink {
                        GmailConnectView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "envelope.badge.fill")
                                .font(.title3)
                                .foregroundStyle(KargoPalette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Boîte Gmail & e-mails")
                                    .font(.body.weight(.medium))
                                Text(
                                    store.gmailConnecte
                                        ? (store.gmailStatus.email_masked.map { "\($0) · \(store.gmailModeConnexionLibelle)" } ?? store.gmailModeConnexionLibelle)
                                        : "Connexion Gmail directe (sans Google Cloud) ou Raccourcis"
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if store.gmailConnecteLocal {
                        Toggle(isOn: $syncGmailAuto) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Synchro Gmail automatique")
                                Text("Détecte nouveaux colis, noms produits, codes PIN et photos")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onChange(of: syncGmailAuto) { _, newValue in
                            KargoReglagesPartages.syncGmailAuto = newValue
                        }
                    }
                }

                Section("Apparence") {
                    Picker("Thème", selection: $apparenceRaw) {
                        ForEach(KargoApparence.allCases) { mode in
                            Text(mode.libelle).tag(mode.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)

                    Toggle(isOn: $heroApercuColisActifs) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Bulle d’aperçu des colis actifs")
                            Text("Affiche le statut et le résumé du colis sur la carte d’accueil.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("setting-hero-parcel-preview")
                    .accessibilityLabel("Bulle d’aperçu des colis actifs")

                    HStack(spacing: 10) {
                        Circle()
                            .fill(KargoPalette.accent)
                            .frame(width: 12, height: 12)
                        Text("Accent unique")
                        Spacer()
                        Text("Graphite")
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Accent unique : Graphite")
                }

                Section("Confidentialité") {
                    Toggle(isOn: $verrouillageFaceID) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Verrouiller Kargo avec Face ID")
                            Text("Face ID ou code iPhone à chaque retour dans l’application")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: verrouillageFaceID) { _, active in
                        guard active else { return }
                        let contexte = LAContext()
                        var erreur: NSError?
                        if !contexte.canEvaluatePolicy(.deviceOwnerAuthentication, error: &erreur) {
                            verrouillageFaceID = false
                            store.afficherBandeau("Configure Face ID ou un code iPhone avant d’activer le verrouillage Kargo.")
                        }
                    }
                }

                Section {
                    Toggle(isOn: $liveActivityAutoJour) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Live Activity auto le jour de livraison")
                            Text("Affiche la carte du colis et la Dynamic Island automatiquement")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("setting-live-activity-auto")
                    .accessibilityLabel("Live Activity auto le jour de livraison")
                    .onChange(of: liveActivityAutoJour) { _, newValue in
                        KargoReglagesPartages.liveActivityAutoJourLivraison = newValue
                        if newValue {
                            Task { await liveManager.synchroniserAutoActivation(colis: store.colis) }
                        }
                    }

                    if let diag = liveManager.messageStatutDiagnostic {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(KargoPalette.ambre)
                                .padding(.top, 2)
                            Text(diag)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle("Alerte si un colis reste bloqué 3 jours", isOn: $alertesBlocage)
                        .onChange(of: alertesBlocage) { _, _ in
                            Task {
                                for colis in store.colis { await NotificationsManager.shared.programmerAlerteBlocage(colis: colis) }
                            }
                        }

                    Toggle("Rappel à proximité d’un point relais", isOn: $rappelsProximite)
                        .onChange(of: rappelsProximite) { _, active in
                            if active {
                                Task {
                                    let ok = await NotificationsManager.shared.demanderAutorisation()
                                    guard ok else {
                                        rappelsProximite = false
                                        store.afficherBandeau("Autorise les notifications dans Réglages iOS › Kargo.")
                                        return
                                    }
                                    let message = KargoLocationManager.shared.configurerRappelsProximite(colis: store.colis, actif: true)
                                    store.afficherBandeau(message)
                                }
                            } else {
                                let message = KargoLocationManager.shared.configurerRappelsProximite(colis: store.colis, actif: false)
                                store.afficherBandeau(message)
                            }
                        }

                    Toggle("Alertes de changement de statut", isOn: $notifsActives)
                        .accessibilityIdentifier("setting-alertes-status")
                        .accessibilityLabel("Alertes de changement de statut")
                        .onChange(of: notifsActives) { _, actif in
                            if actif {
                                Task {
                                    let ok = await NotificationsManager.shared.demanderAutorisation()
                                    if !ok {
                                        notifsActives = false
                                        store.afficherBandeau("Autorise les notifications dans Réglages iOS › Kargo.")
                                    }
                                }
                            }
                        }

                    Toggle(isOn: $masquerPinVerrouille) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Masquer le PIN sur l'écran verrouillé")
                            Text("Live Activity, widgets écran verrouillé et notifications")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("setting-masquer-pin")
                    .accessibilityLabel("Masquer le PIN sur l’écran verrouillé")
                    .onChange(of: masquerPinVerrouille) { _, newValue in
                        KargoReglagesPartages.masquerPinVerrouille = newValue
                        store.synchroniserWidget(reloadImmediat: true)
                        Task { await LiveActivityManager.shared.rafraichirToutes(colis: store.colis) }
                    }

                } header: {
                    Text("Live Activity & notifications")
                }

                Section("Statistiques") {
                    NavigationLink {
                        StatsView()
                    } label: {
                        Label("Statistiques de livraison", systemImage: "chart.bar")
                    }
                }

                Section("Avancé") {
                    NavigationLink {
                        ReglagesAvancesView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "slider.horizontal.3")
                                .foregroundStyle(KargoPalette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Moteur local, clés API & sauvegarde")
                                    .font(.body.weight(.medium))
                                Text("Services et sauvegardes avancés")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("À propos") {
                    LabeledContent("Application", value: "Kargo")
                    LabeledContent("Mode", value: store.modeAutonome ? "Autonome (local)" : "Serveur personnel")
                    LabeledContent("Transporteurs supportés", value: "\(Transporteur.tous.count)")
                    LabeledContent("Version", value: versionComplete)
                }
            }
            .scrollContentBackground(.hidden)
            .background(KargoGlassBackground())
            .tint(KargoPalette.accent)
            .kargoMargeBasTabBar()
            .navigationTitle("Réglages")
        }
    }
}

struct ReglagesAvancesView: View {
    @Environment(KargoStore.self) private var store
    @State private var testNotifMessage: String?

    // Clés locales (Trousseau iOS)
    @State private var localLaposteKey = ""
    @State private var localTrack17Key = ""
    @State private var localGeminiKey = ""
    @State private var localGmailClientId = ""
    @State private var localKeysMessage: String?

    // Export / Import JSON v2 + iCloud
    @State private var afficherImportJSON = false
    @State private var exportURL: URL?
    @State private var syncMessage: String?

    // Serveur personnel hérité (mini-PC, affiché uniquement si activé)
    @State private var serveurURLDraft = ""
    @State private var etatServeurTexte = ""
    @State private var tokenSaisie = ""
    @State private var dernierTokenGenere: String?
    @State private var authActionEnCours = false
    @State private var authMessage: String?
    @State private var laposteKey = ""
    @State private var track17Key = ""
    @State private var keysEnCours = false
    @State private var keysMessage: String?
    @State private var watcherEnabled = false
    @State private var watcherNtfyURL = ""
    @State private var watcherWebhookURL = ""
    @State private var watcherCheckGmail = true
    @State private var watcherCheckParcels = true
    @State private var watcherEnCours = false
    @State private var watcherMessage: String?

    var body: some View {
        @Bindable var bindableStore = store
        let couv = store.couvertureLocale
        let diagCloud = CloudSyncService.diagnostic()

        Form {
            Section("Développeur") {
                Button {
                    Task {
                        testNotifMessage = await NotificationsManager.shared.envoyerTestNotification()
                    }
                } label: {
                    Label("Tester une notification (3 s)", systemImage: "bell.badge.fill")
                }
                if let testNotifMessage {
                    Text(testNotifMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // 1. Couverture locale des 73 transporteurs
            Section {
                LabeledContent("Catalogue complet", value: "\(couv.total) transporteurs")
                LabeledContent("Suivi direct public", value: "\(couv.directsPublics)")
                LabeledContent("API officielle La Poste", value: "\(couv.apiOfficielle)")
                LabeledContent("Couverts via 17TRACK", value: "\(couv.universel17Track)")
            } header: {
                Text("Moteur local Kargo 2.0")
            } footer: {
                Text("Les \(couv.total) transporteurs sont gérés directement depuis ton appareil avec géocodage local (62 hubs + Apple + OSM) et suivi livreur en direct.")
            }

            // 2. Clés API locales dans le Trousseau iOS
            Section {
                HStack {
                    Text("La Poste Suivi v2")
                    Spacer()
                    badgeStatutCle(store.aCleLaPoste)
                }
                SecureField("X-Okapi-Key (Colissimo / Chronopost)", text: $localLaposteKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.subheadline.monospaced())

                HStack {
                    Text("17TRACK API v2.2")
                    Spacer()
                    badgeStatutCle(store.aCle17Track)
                }
                SecureField("17token (tous transporteurs internationaux)", text: $localTrack17Key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.subheadline.monospaced())

                HStack {
                    Text("Google Gemini (IA)")
                    Spacer()
                    badgeStatutCle(store.aCleGemini)
                }
                SecureField("Clé API Gemini (optionnelle — IA locale active)", text: $localGeminiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.subheadline.monospaced())

                HStack {
                    Text("ID Client Gmail OAuth")
                    Spacer()
                    badgeStatutCle(store.aClientIdGmailOAuth)
                }
                TextField("…apps.googleusercontent.com", text: $localGmailClientId)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.caption.monospaced())

                HStack(spacing: 10) {
                    Button("Enregistrer dans le Trousseau") {
                        enregistrerClesLocales()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        localLaposteKey.isEmpty
                            && localTrack17Key.isEmpty
                            && localGeminiKey.isEmpty
                            && localGmailClientId.trimmingCharacters(in: .whitespacesAndNewlines) == (GmailOAuthService.shared.clientIdActuel ?? "")
                    )

                    if store.aCleLaPoste || store.aCle17Track || store.aCleGemini {
                        Button("Effacer", role: .destructive) {
                            store.enregistrerClesLocales(laposteKey: "", track17Key: "", geminiKey: "")
                            localLaposteKey = ""
                            localTrack17Key = ""
                            localGeminiKey = ""
                            localKeysMessage = "Clés API locales supprimées du Trousseau."
                        }
                        .buttonStyle(.bordered)
                    }
                }

                if let localKeysMessage {
                    Text(localKeysMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Clés API locales (Trousseau iOS)")
            } footer: {
                Text("Stockées uniquement dans le Trousseau chiffré de cet iPhone/iPad. Aucune clé n'est requise pour démarrer : l'IA locale et le suivi direct fonctionnent sans compte.")
            }

            // 3. iCloud (facultatif) & Sauvegarde portable JSON v2
            Section {
                Toggle("Synchronisation iCloud (CloudKit)", isOn: $bindableStore.cloudSyncActive)
                    .disabled(!CloudSyncService.cloudKitDisponibleDansBuild)

                Text(diagCloud.libelle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if CloudSyncService.cloudKitDisponibleDansBuild && store.cloudSyncActive {
                    if let d = store.derniereSynchroCloudKit {
                        LabeledContent("Dernière synchro iCloud", value: d.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated).hour().minute()))
                    }
                    Button {
                        Task { await store.synchroniserCloudKit(silencieux: false) }
                    } label: {
                        HStack {
                            Label("Synchroniser iCloud maintenant", systemImage: "icloud.and.arrow.up")
                            Spacer()
                            if store.enSyncCloudKit { ProgressView() }
                        }
                    }
                    .disabled(store.enSyncCloudKit)
                }

                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("Exporter colis et preuves", systemImage: "square.and.arrow.up")
                    }
                }

                Button {
                    afficherImportJSON = true
                } label: {
                    Label("Importer une sauvegarde (JSON)", systemImage: "square.and.arrow.down")
                }

                if let syncMessage {
                    Text(syncMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Sauvegarde portable & iCloud")
            } footer: {
                Text("La sauvegarde portable v2 préserve tes colis, leur historique et les photos de preuve pour les transférer facilement entre iPhone et iPad, y compris via SideStore.")
            }

            // 4. Raccourcis Siri & bouton Action
            Section {
                SiriTipView(intent: ProchainColisIntent())
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                SiriTipView(intent: CopierCodeRetraitIntent())
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                SiriTipView(intent: ItineraireRelaisIntent())
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                SiriTipView(intent: ImporterEmailColisIntent())
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text("« Où est mon prochain colis sur Kargo ? »")
                        .font(.caption.weight(.medium))
                    Text("« Copier mon code de retrait dans Kargo »")
                        .font(.caption.weight(.medium))
                    Text("« Itinéraire vers mon point relais dans Kargo »")
                        .font(.caption.weight(.medium))
                    Text("« Importer un e-mail dans Kargo »")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(.secondary)
            } header: {
                Text("Raccourcis Siri & bouton Action")
            } footer: {
                Text("Ces actions fonctionnent 100 % localement dans Siri, l'app Raccourcis et le bouton Action de ton iPhone.")
            }

            // 5. Données de démonstration
            Section("Données de démonstration") {
                Button {
                    store.chargerDemos()
                } label: {
                    Label("Charger 3 colis de démo", systemImage: "sparkles")
                }
                if store.aDesDemos {
                    Button(role: .destructive) {
                        store.supprimerDemos()
                    } label: {
                        Label("Quitter le mode démonstration", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }

            // 6. Serveur personnel hérité (mini-PC) — strictement optionnel
            Section {
                Toggle("Activer le serveur personnel (mini-PC)", isOn: $bindableStore.serveurPersonnelActive)
                Text("Désactivé par défaut dans Kargo 2.0. Active cette option uniquement si tu souhaites utiliser ton ancien serveur mini-PC en complément.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if store.serveurPersonnelActive {
                    TextField("URL du mini-PC", text: $serveurURLDraft)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline.monospaced())
                        .onSubmit { appliquerEtTesterServeur() }

                    HStack(spacing: 10) {
                        Button("Tailscale") {
                            serveurURLDraft = TrackingClient.defaultServerURL
                            appliquerEtTesterServeur()
                        }
                        .buttonStyle(.bordered)
                        Button("LAN Maison") {
                            serveurURLDraft = TrackingClient.lanServerURL
                            appliquerEtTesterServeur()
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                        Button("Tester") {
                            appliquerEtTesterServeur()
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if !etatServeurTexte.isEmpty {
                        Text(etatServeurTexte)
                            .font(.caption)
                            .foregroundStyle(store.serveurEnLigne == true ? KargoPalette.emeraude : KargoPalette.carmin)
                    }
                }
            } header: {
                Text("Serveur personnel hérité (optionnel)")
            }

            // Sous-sections serveur uniquement visibles si le mode mini-PC est explicitement activé
            if store.serveurPersonnelActive {
                Section {
                    HStack {
                        Label("Protection Bearer", systemImage: store.authProtected ? "lock.shield.fill" : "shield")
                            .foregroundStyle(store.authProtected ? KargoPalette.emeraude : .secondary)
                        Spacer()
                        Text(store.authProtected ? "Protégé" : "Non protégé")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((store.authProtected ? KargoPalette.emeraude : KargoPalette.ambre).opacity(0.14), in: .capsule)
                            .foregroundStyle(store.authProtected ? KargoPalette.emeraude : KargoPalette.ambre)
                    }

                    if !store.authProtected {
                        Button {
                            Task { await activerOuRenouvelerAuth() }
                        } label: {
                            Label("Activer la protection (1 tap)", systemImage: "key.fill")
                        }
                        .disabled(authActionEnCours)
                    } else {
                        Button {
                            Task { await activerOuRenouvelerAuth() }
                        } label: {
                            Label("Renouveler le jeton Bearer", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(authActionEnCours)

                        SecureField("Coller un jeton existant (ex: iPad)", text: $tokenSaisie)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.subheadline.monospaced())

                        if !tokenSaisie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button {
                                Task { await appairerJeton() }
                            } label: {
                                Label("Appairer cet appareil", systemImage: "link.badge.plus")
                            }
                            .disabled(authActionEnCours)
                        }

                        Button(role: .destructive) {
                            Task { await desactiverAuth() }
                        } label: {
                            Label("Désactiver la protection", systemImage: "lock.open")
                        }
                        .disabled(authActionEnCours)
                    }

                    if let gen = dernierTokenGenere {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Copie ce jeton pour appairer un 2e appareil (iPad) :")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack {
                                Text(gen)
                                    .font(.caption2.monospaced())
                                    .textSelection(.enabled)
                                    .lineLimit(2)
                                Spacer()
                                Button {
                                    UIPasteboard.general.string = gen
                                    KargoHaptics.success()
                                    store.afficherBandeau("Jeton copié !")
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }

                    if let authMessage {
                        Text(authMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Sécurité du serveur mini-PC")
                }

                Section {
                    HStack {
                        Text("La Poste (serveur)")
                        Spacer()
                        badgeStatutCle(store.apiKeysStatus.laposte_configured)
                    }
                    SecureField("X-Okapi-Key mini-PC", text: $laposteKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline.monospaced())

                    HStack {
                        Text("17TRACK (serveur)")
                        Spacer()
                        badgeStatutCle(store.apiKeysStatus.track17_configured)
                    }
                    SecureField("17token mini-PC", text: $track17Key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline.monospaced())

                    HStack(spacing: 10) {
                        Button("Enregistrer") {
                            Task { await enregistrerClesServeur() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(keysEnCours || (laposteKey.isEmpty && track17Key.isEmpty))

                        if store.apiKeysStatus.laposte_configured || store.apiKeysStatus.track17_configured {
                            Button("Effacer", role: .destructive) {
                                Task { await effacerClesServeur() }
                            }
                            .buttonStyle(.bordered)
                            .disabled(keysEnCours)
                        }
                    }

                    if let keysMessage {
                        Text(keysMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Clés API sur le mini-PC")
                }

                Section {
                    Toggle("Surveillance auto (15 min)", isOn: $watcherEnabled)
                    Toggle("Vérifier les colis actifs", isOn: $watcherCheckParcels)
                    Toggle("Vérifier Gmail", isOn: $watcherCheckGmail)
                    TextField("URL ntfy (ex: https://ntfy.sh/mon-topic)", text: $watcherNtfyURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.caption.monospaced())
                    TextField("URL webhook JSON (optionnel)", text: $watcherWebhookURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.caption.monospaced())

                    HStack(spacing: 10) {
                        Button("Sauvegarder") {
                            Task { await sauvegarderWatcher() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(watcherEnCours || store.watcherStatus == nil)

                        Button {
                            Task { await testerWatcher() }
                        } label: {
                            if watcherEnCours { ProgressView() } else { Text("Vérifier maintenant") }
                        }
                        .buttonStyle(.bordered)
                        .disabled(watcherEnCours)
                    }

                    if let ws = store.watcherStatus, let last = ws.last_run {
                        Text("Dernière vérif. : \(last)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let watcherMessage {
                        Text(watcherMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Watcher mini-PC (alertes app fermée)")
                }

                Section {
                    if let d = store.derniereSynchroMultiAppareils {
                        LabeledContent("Dernière synchro", value: d.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated).hour().minute()))
                    } else {
                        LabeledContent("Dernière synchro", value: "Jamais")
                    }
                    Button {
                        Task { await store.synchroniserMultiAppareils(silencieux: false) }
                    } label: {
                        if store.enSyncMultiAppareils {
                            HStack { ProgressView(); Text("Synchronisation…") }
                        } else {
                            Label("Synchroniser avec le mini-PC", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(store.enSyncMultiAppareils)

                    Button {
                        Task {
                            let msg = await store.relancerSynchroPreuves()
                            withAnimation(.easeInOut(duration: 0.25)) { syncMessage = msg.isEmpty ? nil : msg }
                        }
                    } label: {
                        if store.enRelancepreuves {
                            HStack { ProgressView(); Text("Relance en cours…") }
                        } else {
                            Label("Relancer la synchro des preuves", systemImage: "arrow.up.doc")
                        }
                    }
                    .disabled(store.enRelancepreuves)
                } header: {
                    Text("Synchro mini-PC")
                }
            }
        }
        .kargoMargeBasTabBar()
        .navigationTitle("Avancé")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            serveurURLDraft = store.serveurURL
            localGmailClientId = GmailOAuthService.shared.clientIdActuel ?? ""
            store.rafraichirEtatLocal()
            store.rafraichirFilePreuves()
            chargerEtatWatcherLocal()
            preparerExportURL()
        }
        .onChange(of: store.colis.count) { _, _ in
            preparerExportURL()
        }
        .fileImporter(isPresented: $afficherImportJSON, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    let n = try store.importerColisJSON(data)
                    syncMessage = "\(n) nouveau(x) colis importé(s) avec succès."
                } catch {
                    KargoHaptics.error()
                    syncMessage = "Import impossible : \(error.localizedDescription)"
                }
            case .failure(let err):
                syncMessage = "Sélection annulée : \(err.localizedDescription)"
            }
        }
    }

    private func badgeStatutCle(_ configured: Bool) -> some View {
        Text(configured ? "Actif" : "Non configuré")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background((configured ? KargoPalette.emeraude : Color.secondary).opacity(0.14), in: .capsule)
            .foregroundStyle(configured ? KargoPalette.emeraude : .secondary)
    }

    private func enregistrerClesLocales() {
        store.enregistrerClesLocales(
            laposteKey: localLaposteKey.isEmpty ? nil : localLaposteKey,
            track17Key: localTrack17Key.isEmpty ? nil : localTrack17Key,
            geminiKey: localGeminiKey.isEmpty ? nil : localGeminiKey,
            gmailClientId: localGmailClientId
        )
        localLaposteKey = ""
        localTrack17Key = ""
        localGeminiKey = ""
        localKeysMessage = "Clés enregistrées dans le Trousseau iOS."
    }

    private func appliquerEtTesterServeur() {
        let propre = serveurURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !propre.isEmpty {
            store.serveurURL = propre
        }
        Task { await pingServeur() }
    }

    private func pingServeur() async {
        await store.verifierServeur()
        chargerEtatWatcherLocal()
        if store.serveurEnLigne == true {
            KargoHaptics.success()
            etatServeurTexte = "Connecté à kargo-server via \(store.nomConnexionServeur)."
        } else {
            KargoHaptics.error()
            etatServeurTexte = "Serveur injoignable. Vérifie Tailscale ou ton réseau Wi-Fi."
        }
    }

    private func activerOuRenouvelerAuth() async {
        authActionEnCours = true
        defer { authActionEnCours = false }
        let nouveau = KeychainHelper.genererTokenAleatoire()
        do {
            try await store.activerProtectionServeur(tokenManuel: nouveau)
            dernierTokenGenere = nouveau
            authMessage = "Jeton enregistré dans le Trousseau iOS."
        } catch {
            KargoHaptics.error()
            authMessage = error.localizedDescription
        }
    }

    private func appairerJeton() async {
        authActionEnCours = true
        defer { authActionEnCours = false }
        do {
            try await store.appairerTokenExistant(tokenSaisie)
            tokenSaisie = ""
            authMessage = "Appareil appairé avec succès."
        } catch {
            authMessage = error.localizedDescription
        }
    }

    private func desactiverAuth() async {
        authActionEnCours = true
        defer { authActionEnCours = false }
        do {
            try await store.desactiverProtectionServeur()
            dernierTokenGenere = nil
            authMessage = "Protection Bearer désactivée."
        } catch {
            KargoHaptics.error()
            authMessage = error.localizedDescription
        }
    }

    private func enregistrerClesServeur() async {
        keysEnCours = true
        defer { keysEnCours = false }
        do {
            try await store.enregistrerClesAPI(
                laposteKey: laposteKey.isEmpty ? nil : laposteKey,
                track17Key: track17Key.isEmpty ? nil : track17Key
            )
            laposteKey = ""
            track17Key = ""
            keysMessage = "Clés enregistrées sur ton mini-PC."
        } catch {
            KargoHaptics.error()
            keysMessage = error.localizedDescription
        }
    }

    private func effacerClesServeur() async {
        keysEnCours = true
        defer { keysEnCours = false }
        do {
            try await store.enregistrerClesAPI(laposteKey: "", track17Key: "")
            keysMessage = "Clés API mini-PC effacées."
        } catch {
            KargoHaptics.error()
            keysMessage = error.localizedDescription
        }
    }

    private func chargerEtatWatcherLocal() {
        guard let ws = store.watcherStatus else { return }
        watcherEnabled = ws.enabled
        watcherNtfyURL = ws.ntfy_url
        watcherWebhookURL = ws.webhook_url
        watcherCheckGmail = ws.check_gmail
        watcherCheckParcels = ws.check_parcels
    }

    private func sauvegarderWatcher() async {
        watcherEnCours = true
        defer { watcherEnCours = false }
        do {
            try await store.enregistrerConfigWatcher(
                enabled: watcherEnabled,
                ntfyURL: watcherNtfyURL,
                webhookURL: watcherWebhookURL,
                checkGmail: watcherCheckGmail,
                checkParcels: watcherCheckParcels
            )
            watcherMessage = "Configuration sauvegardée."
        } catch {
            KargoHaptics.error()
            watcherMessage = error.localizedDescription
        }
    }

    private func testerWatcher() async {
        watcherEnCours = true
        defer { watcherEnCours = false }
        do {
            let res = try await store.lancerWatcherMaintenant()
            watcherMessage = res.summary ?? "\(res.checked_parcels) colis vérifié(s), \(res.alerts_sent) alerte(s)."
        } catch {
            KargoHaptics.error()
            watcherMessage = error.localizedDescription
        }
    }

    private func preparerExportURL() {
        guard let data = try? store.exporterColisJSON() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kargo-sauvegarde-v2.json")
        if (try? data.write(to: url, options: .atomic)) != nil {
            exportURL = url
        }
    }
}
