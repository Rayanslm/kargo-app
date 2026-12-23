import SwiftUI

enum TVMainTab: Hashable {
    case enCours
    case livres
    case reglages
}

struct TVRootView: View {
    @ObservedObject var store: TVStore
    @State private var selectedTab: TVMainTab = .enCours
    @State private var selectedParcelId: UUID? = nil

    let initialScreen: TVScreenRoute?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if store.needsPairing {
                TVPairingView(store: store)
            } else {
                TabView(selection: $selectedTab) {
                    TVHomeView(store: store, selectedParcelId: $selectedParcelId)
                        .tabItem {
                            Label("En cours", systemImage: "shippingbox.fill")
                        }
                        .tag(TVMainTab.enCours)

                    TVDeliveredView(store: store)
                        .tabItem {
                            Label("Livrés", systemImage: "checkmark.seal.fill")
                        }
                        .tag(TVMainTab.livres)

                    TVSettingsView(store: store)
                        .tabItem {
                            Label("Réglages", systemImage: "gearshape.fill")
                        }
                        .tag(TVMainTab.reglages)
                }
            }

            if let toast = store.activeToast {
                TVStatusToastView(alert: toast)
                    .padding(.top, 52)
                    .padding(.trailing, 80)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onOpenURL { url in
            handleDeepLink(url)
        }
        .onAppear {
            applyInitialScreenIfNeeded()
        }
    }

    private func applyInitialScreenIfNeeded() {
        guard let initialScreen else {
            if !store.isDemoMode {
                Task { await store.syncFromServer() }
            }
            return
        }
        switch initialScreen {
        case .accueil:
            store.enableDemoMode(withSampleToast: false)
            selectedTab = .enCours
            selectedParcelId = nil
        case .detail:
            store.enableDemoMode(withSampleToast: false)
            selectedTab = .enCours
            selectedParcelId = store.activeParcels.first?.id
        case .livres:
            store.enableDemoMode(withSampleToast: false)
            selectedTab = .livres
            selectedParcelId = nil
        case .reglages:
            store.enableDemoMode(withSampleToast: false)
            selectedTab = .reglages
            selectedParcelId = nil
        case .alerte:
            store.enableDemoMode(withSampleToast: true)
            selectedTab = .enCours
            selectedParcelId = nil
        case .vide:
            store.enableEmptyMode()
            selectedTab = .enCours
            selectedParcelId = nil
        case .jumelage:
            store.enablePairingPreviewMode()
        case .horsligne:
            store.enableOfflineDemoMode()
            selectedTab = .enCours
            selectedParcelId = nil
        }
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme == "kargotv" else { return }
        if url.host == "parcel" {
            let tracking = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if let match = store.colis.first(where: { $0.numeroSuivi.caseInsensitiveCompare(tracking) == .orderedSame }) {
                selectedTab = match.statut == .delivered ? .livres : .enCours
                selectedParcelId = match.id
            }
        }
    }
}
