import SwiftUI

struct ReglagesView: View {
    @Environment(KargoStore.self) private var store
    @AppStorage(NotificationsManager.enabledKey) private var notifsActives = true
    @AppStorage(KargoAccent.key) private var accentRaw = KargoAccent.cobalt.rawValue

    @State private var etatServeurTexte = ""
    @State private var testNotifMessage: String?

    var body: some View {
        @Bindable var bindableStore = store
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
                                Text(store.gmailStatus.connected ? (store.gmailStatus.email_masked ?? "Connecté") : "Connecter pour importer tes colis")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Statistiques") {
                    NavigationLink {
                        StatsView()
                    } label: {
                        Label("Statistiques de livraison", systemImage: "chart.bar.xaxis")
                    }
                }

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
                    Text("Bascule automatique entre Tailscale et LAN maison. Le serveur gère la synchro Gmail IMAP chiffrée, le suivi des transporteurs et le géocodage OpenStreetMap.")
                }

                Section("Notifications") {
                    Toggle("Alertes de changement de statut", isOn: $notifsActives)
                        .onChange(of: notifsActives) { _, actif in
                            if actif {
                                Task {
                                    let ok = await NotificationsManager.shared.demanderAutorisation()
                                    if !ok {
                                        notifsActives = false
                                        testNotifMessage = "Autorise les notifications dans Réglages iOS › Kargo."
                                    }
                                }
                            }
                        }
                    Button {
                        Task {
                            testNotifMessage = await NotificationsManager.shared.envoyerTestNotification()
                        }
                    } label: {
                        Label("Tester une notification (3s)", systemImage: "bell.badge.fill")
                    }
                    if let testNotifMessage {
                        Text(testNotifMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Apparence") {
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

                Section("À propos") {
                    LabeledContent("Application", value: "Kargo")
                    LabeledContent("Transporteurs supportés", value: "\(Transporteur.tous.count)+")
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.5")
                }
            }
            .navigationTitle("Réglages")
        }
    }

    private func pingServeur() async {
        await store.verifierServeur()
        if store.serveurEnLigne == true {
            etatServeurTexte = "Connecté à kargo-server via \(store.nomConnexionServeur) (33 transporteurs prêts)."
        } else {
            etatServeurTexte = "Serveur injoignable. Vérifie Tailscale ou ton réseau Wi-Fi."
        }
    }
}
