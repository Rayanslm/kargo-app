import SwiftUI
import UIKit
import UserNotifications
import UniformTypeIdentifiers
import AppIntents

struct ReglagesView: View {
    @Environment(KargoStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    var estFeuille: Bool = false
    @AppStorage(NotificationsManager.enabledKey) private var notifsActives = true
    @AppStorage(NotificationsManager.customsAlertsEnabledKey) private var alerteDouaneActive = true
    @AppStorage(NotificationsManager.stagnationAlertsEnabledKey) private var alerteSansMouvementActive = true
    @AppStorage(KargoReglagesPartages.masquerPinVerrouilleKey) private var masquerPinVerrouille = false
    @State private var notifsRefusees = false
    @AppStorage(KargoAccent.key) private var accentRaw = KargoAccent.cobalt.rawValue
    @AppStorage(KargoApparence.key) private var apparenceRaw = KargoApparence.systeme.rawValue

    @State private var testNotifMessage: String?


    private func actualiserStatutNotifications() async {
        let status = await NotificationsManager.shared.statutAutorisation()
        notifsRefusees = (status == .denied)
    }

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
                                .foregroundStyle(store.gmailStatus.connected ? KargoPalette.emeraude : Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Boîte Gmail")
                                    .font(.body.weight(.medium))
                                Text(store.gmailStatus.connected ? (store.gmailStatus.email_masked ?? "Connecté") : "Connecter pour importer tes colis et codes de retrait")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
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

                    Picker("Couleur d'accent", selection: $accentRaw) {
                        ForEach(KargoAccent.allCases) { acc in
                            HStack {
                                Circle().fill(acc.couleur).frame(width: 12, height: 12)
                                Text(acc.nom)
                            }
                            .tag(acc.rawValue)
                        }
                    }
                }

                Section {
                    Toggle("Alertes de changement de statut", isOn: $notifsActives)
                        .disabled(notifsRefusees)
                        .onChange(of: notifsActives) { _, actif in
                            if actif {
                                Task {
                                    let ok = await NotificationsManager.shared.demanderAutorisation()
                                    await actualiserStatutNotifications()
                                    if !ok {
                                        notifsActives = false
                                        testNotifMessage = "Autorise les notifications dans Réglages iOS › Kargo."
                                    }
                                }
                            }
                        }

                    Toggle(isOn: $alerteDouaneActive) {
                        Label("Passage en douane", systemImage: "building.columns")
                    }
                    .disabled(notifsRefusees)
                    .onChange(of: alerteDouaneActive) { _, actif in
                        if actif {
                            Task {
                                _ = await NotificationsManager.shared.demanderAutorisation()
                                await actualiserStatutNotifications()
                            }
                        }
                    }

                    Toggle(isOn: $alerteSansMouvementActive) {
                        Label("Sans mouvement depuis 72 h", systemImage: "clock.badge.exclamationmark")
                    }
                    .disabled(notifsRefusees)
                    .onChange(of: alerteSansMouvementActive) { _, actif in
                        if actif {
                            Task {
                                _ = await NotificationsManager.shared.demanderAutorisation()
                                await actualiserStatutNotifications()
                            }
                        }
                    }

                    if notifsRefusees {
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("Autoriser les notifications", systemImage: "gear")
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
                    .onChange(of: masquerPinVerrouille) { _, newValue in
                        KargoReglagesPartages.masquerPinVerrouille = newValue
                        store.synchroniserWidget(reloadImmediat: true)
                        Task { await LiveActivityManager.shared.rafraichirToutes(colis: store.colis) }
                    }

                    Button {
                        Task {
                            testNotifMessage = await NotificationsManager.shared.envoyerTestNotification()
                            await actualiserStatutNotifications()
                        }
                    } label: {
                        Label("Tester une notification (3s)", systemImage: "bell.badge.fill")
                    }

                    if let testNotifMessage {
                        Text(testNotifMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Notifications & confidentialité")
                } footer: {
                    Text("Une seule alerte par blocage. Les indications restent visibles dans l'app.")
                }

                Section("Statistiques") {
                    NavigationLink {
                        StatsView()
                    } label: {
                        Label("Statistiques de livraison", systemImage: "chart.bar.xaxis")
                    }
                }

                Section("Avancé") {
                    NavigationLink {
                        ReglagesAvancesView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "slider.horizontal.3")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Réglages avancés")
                                    .font(.body.weight(.medium))
                                Text("Serveur mini-PC, sécurité Bearer, clés API, synchro")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("À propos") {
                    LabeledContent("Application", value: "Kargo")
                    LabeledContent("Transporteurs supportés", value: "\(Transporteur.tous.count)+")
                    LabeledContent("Version", value: versionComplete)
                }
            }
            .contentMargins(.bottom, 28, for: .scrollContent)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await actualiserStatutNotifications() }
                }
            }
            .navigationTitle("Réglages")
            .toolbar {
                if estFeuille {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fermer") { dismiss() }
                    }
                }
            }
            .onAppear {
                KargoReglagesPartages.masquerPinVerrouille = masquerPinVerrouille
                Task { await actualiserStatutNotifications() }
            }
        }
    }
}

struct ReglagesAvancesView: View {
    @Environment(KargoStore.self) private var store

    @State private var etatServeurTexte = ""

    // Sécurité Bearer
    @State private var tokenSaisie = ""
    @State private var dernierTokenGenere: String?
    @State private var authActionEnCours = false
    @State private var authMessage: String?

    // Clés API transporteurs
    @State private var laposteKey = ""
    @State private var track17Key = ""
    @State private var keysEnCours = false
    @State private var keysMessage: String?

    // Watcher push 15 min
    @State private var watcherEnabled = false
    @State private var watcherNtfyURL = ""
    @State private var watcherWebhookURL = ""
    @State private var watcherCheckGmail = true
    @State private var watcherCheckParcels = true
    @State private var watcherEnCours = false
    @State private var watcherMessage: String?

    // Export / Import JSON
    @State private var afficherImportJSON = false
    @State private var exportURL: URL?
    @State private var syncMessage: String?

    var body: some View {
        @Bindable var bindableStore = store
        Form {
            Section {
                TextField("URL du mini-PC", text: $bindableStore.serveurURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.subheadline.monospaced())

                HStack(spacing: 10) {
                    Button("Tailscale") {
                        store.serveurURL = TrackingClient.defaultServerURL
                        Task { await pingServeur() }
                    }
                    .buttonStyle(.bordered)
                    Button("LAN Maison") {
                        store.serveurURL = TrackingClient.lanServerURL
                        Task { await pingServeur() }
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button("Tester") {
                        Task { await pingServeur() }
                    }
                    .buttonStyle(.borderedProminent)
                }

                if !etatServeurTexte.isEmpty {
                    Text(etatServeurTexte)
                        .font(.caption)
                        .foregroundStyle(store.serveurEnLigne == true ? KargoPalette.emeraude : KargoPalette.carmin)
                }
            } header: {
                Text("Serveur Kargo (mini-PC)")
            } footer: {
                Text("Bascule automatique entre Tailscale et LAN maison. Le serveur gère Gmail IMAP chiffré, le suivi des transporteurs et le géocodage précis des points relais.")
            }

            // Sécurité Bearer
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
                Text("Sécurité du serveur")
            } footer: {
                Text("Le jeton Bearer est stocké dans le Trousseau iOS et chiffré (Fernet) sur ton mini-PC. Les routes /health et /auth/status restent publiques.")
            }

            // Clés API transporteurs
            Section {
                HStack {
                    Text("La Poste Suivi v2")
                    Spacer()
                    badgeStatutCle(store.apiKeysStatus.laposte_configured)
                }
                SecureField("X-Okapi-Key (Colissimo / Chronopost)", text: $laposteKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.subheadline.monospaced())

                HStack {
                    Text("17TRACK API v2.2")
                    Spacer()
                    badgeStatutCle(store.apiKeysStatus.track17_configured)
                }
                SecureField("17token (DPD, GLS, Mondial Relay, UPS…)", text: $track17Key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.subheadline.monospaced())

                HStack(spacing: 10) {
                    Button("Enregistrer") {
                        Task { await enregistrerCles() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(keysEnCours || (laposteKey.isEmpty && track17Key.isEmpty))

                    if store.apiKeysStatus.laposte_configured || store.apiKeysStatus.track17_configured {
                        Button("Effacer tout", role: .destructive) {
                            Task { await effacerCles() }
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
                Text("Clés API transporteurs (optionnel)")
            } footer: {
                Text("Stockées chiffrées sur ton mini-PC (jamais renvoyées en clair). Débloque le suivi détaillé sur les transporteurs français et internationaux.")
            }

            // Alertes push (app fermée) — Watcher 15 min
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
                    .disabled(watcherEnCours)

                    Button {
                        Task { await testerWatcher() }
                    } label: {
                        if watcherEnCours {
                            ProgressView()
                        } else {
                            Text("Vérifier maintenant")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(watcherEnCours)
                }

                if let ws = store.watcherStatus, let last = ws.last_run {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dernière vérif. : \(last)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let summary = ws.last_summary {
                            Text(summary)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let watcherMessage {
                    Text(watcherMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Alertes push (app fermée)")
            } footer: {
                Text("Le timer systemd du mini-PC vérifie tes colis et Gmail toutes les 15 min et envoie une alerte ntfy/webhook avec le code de retrait dès qu'un colis arrive en relais.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineSpacing(4)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
            }

            // Synchro multi-appareils & Export/Import JSON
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
                        HStack {
                            ProgressView()
                            Text("Synchronisation…")
                        }
                    } else {
                        Label("Synchroniser maintenant", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(store.enSyncMultiAppareils)

                VStack(alignment: .leading, spacing: 4) {
                    let attente = store.pendingUploadCount + store.pendingDeleteCount
                    Label(
                        attente == 0 ? "Preuves photo : tout est synchronisé" : "Preuves photo : \(store.pendingUploadCount) envoi\(store.pendingUploadCount > 1 ? "s" : "") · \(store.pendingDeleteCount) suppression\(store.pendingDeleteCount > 1 ? "s" : "") en attente",
                        systemImage: attente == 0 ? "checkmark.icloud" : "clock.arrow.circlepath"
                    )
                    .font(.subheadline)
                    .foregroundStyle(attente == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange))
                    .contentTransition(.numericText())
                    if let d = store.dernierePurgePreuves {
                        Text("Dernière purge serveur : \(d.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).day().month(.abbreviated).hour().minute())) · \(store.dernierNombrePurges ?? 0) supprimée\((store.dernierNombrePurges ?? 0) > 1 ? "s" : "")\(store.nbPreuvesServeur.map { " · \($0) stockée\($0 > 1 ? "s" : "")" } ?? "")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    Task {
                        let msg = await store.relancerSynchroPreuves()
                        withAnimation(.easeInOut(duration: 0.25)) { syncMessage = msg.isEmpty ? nil : msg }
                    }
                } label: {
                    if store.enRelancepreuves {
                        HStack {
                            ProgressView()
                            Text("Relance en cours…")
                        }
                    } else {
                        Label("Relancer la synchro des preuves", systemImage: "arrow.up.doc")
                    }
                }
                .disabled(store.enRelancepreuves)

                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("Exporter mes colis (JSON)", systemImage: "square.and.arrow.up")
                    }
                }

                Button {
                    afficherImportJSON = true
                } label: {
                    Label("Importer des colis (JSON)", systemImage: "square.and.arrow.down")
                }

                if let syncMessage {
                    Text(syncMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Synchro iPhone ↔ iPad & sauvegarde")
            } footer: {
                Text("Compatible SideStore sans compte iCloud payant : la fusion par date de modification et suppressions passe directement par ton mini-PC.")
            }

            Section {
                SiriTipView(intent: ProchainColisIntent())
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                SiriTipView(intent: CopierCodeRetraitIntent())
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                SiriTipView(intent: ItineraireRelaisIntent())
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text("« Où est mon prochain colis sur Kargo ? »")
                        .font(.caption.weight(.medium))
                    Text("« Copier mon code de retrait dans Kargo »")
                        .font(.caption.weight(.medium))
                    Text("« Itinéraire vers mon point relais dans Kargo »")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(.secondary)
            } header: {
                Text("Raccourcis Siri & bouton Action")
            } footer: {
                Text("Ces trois actions sont disponibles immédiatement dans Siri, l'app Raccourcis et le bouton Action de ton iPhone.")
            }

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
                        Label("Supprimer les colis de démo", systemImage: "trash")
                    }
                }
            }
        }
        .contentMargins(.bottom, 28, for: .scrollContent)
        .navigationTitle("Avancé")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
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

    private func pingServeur() async {
        await store.verifierServeur()
        chargerEtatWatcherLocal()
        if store.serveurEnLigne == true {
            KargoHaptics.success()
            etatServeurTexte = "Connecté à kargo-server via \(store.nomConnexionServeur) (\(Transporteur.tous.count) transporteurs prêts)."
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

    private func enregistrerCles() async {
        keysEnCours = true
        defer { keysEnCours = false }
        do {
            try await store.enregistrerClesAPI(
                laposteKey: laposteKey.isEmpty ? nil : laposteKey,
                track17Key: track17Key.isEmpty ? nil : track17Key
            )
            laposteKey = ""
            track17Key = ""
            keysMessage = "Clés enregistrées et chiffrées sur ton mini-PC."
        } catch {
            KargoHaptics.error()
            keysMessage = error.localizedDescription
        }
    }

    private func effacerCles() async {
        keysEnCours = true
        defer { keysEnCours = false }
        do {
            try await store.enregistrerClesAPI(laposteKey: "", track17Key: "")
            keysMessage = "Clés API effacées."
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
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kargo-colis-export.json")
        if (try? data.write(to: url, options: .atomic)) != nil {
            exportURL = url
        }
    }
}
