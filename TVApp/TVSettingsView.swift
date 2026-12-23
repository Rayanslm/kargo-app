import SwiftUI

struct TVSettingsView: View {
    @ObservedObject var store: TVStore

    var body: some View {
        ZStack {
            TVBackdrop()

            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    Text("Réglages")
                        .font(.title3)
                        .fontWeight(.semibold)

                    // État connexion (consultation seule : la configuration serveur reste sur iPhone/iPad)
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Connexion au serveur Kargo")
                            .font(.headline)

                        HStack {
                            Text("Statut")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(connectionStatusLabel)
                                .font(.callout)
                                .fontWeight(.semibold)
                        }

                        HStack {
                            Text("Dernière synchronisation")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(TVStore.formattedHour(store.lastSyncDate))
                                .font(.callout)
                        }

                        Text("L'ajout de colis, Gmail et la configuration du serveur se font sur ton iPhone ou iPad.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 24) {
                            Button("Actualiser") {
                                Task { await store.manualRefreshAll() }
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Jumeler à nouveau") {
                                store.revokeLocalToken()
                                store.startPairing()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(32)
                    .background(TVPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    // Badge icône & limites réelles de tvOS
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Alertes sur Apple TV")
                            .font(.headline)

                        Text("Lorsque Kargo est ouvert, les changements de statut s'affichent pendant 5 secondes en haut à droite. App fermée, tvOS n'affiche ni bannières ni Live Activities : seul le badge sur l'icône est pris en charge.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 24) {
                            Button(store.badgeManager.authorizationStatus == .authorized ? "Badge sur l'icône activé" : "Autoriser le badge sur l'icône") {
                                Task {
                                    _ = await store.badgeManager.requestBadgeAuthorization()
                                    await store.badgeManager.updateBadge(count: store.badgeTargetCount)
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(32)
                    .background(TVPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    // Mode démonstration
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Données d'exemple")
                            .font(.headline)

                        Button(store.isDemoMode ? "Quitter les données d'exemple" : "Afficher des données d'exemple") {
                            if store.isDemoMode {
                                store.isDemoMode = false
                                Task { await store.syncFromServer() }
                            } else {
                                store.enableDemoMode(withSampleToast: false)
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(32)
                    .background(TVPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 60)
            }
        }
    }

    private var connectionStatusLabel: String {
        if store.isDemoMode { return "Données d'exemple" }
        if store.needsPairing { return "Jumelage requis" }
        if store.isOffline { return "Hors ligne" }
        if store.serverConnected { return "Connecté (lecture seule)" }
        return "En attente"
    }
}
