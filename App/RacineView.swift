import SwiftUI

struct RacineView: View {
    @Environment(KargoStore.self) private var store
    @State private var onglet = 0
    @State private var captureFeuille: String?
    @State private var captureTransporteur = "auto"

    var body: some View {
        TabView(selection: $onglet) {
            Tab("Colis", systemImage: "shippingbox.fill", value: 0) {
                ColisListView()
            }
            Tab("Carte", systemImage: "map.fill", value: 1) {
                CarteColisView()
            }
            Tab("Archives", systemImage: "archivebox.fill", value: 2) {
                ArchivesView()
            }
            Tab("Réglages", systemImage: "gearshape.fill", value: 3) {
                ReglagesView()
            }
        }
        .overlay(alignment: .bottom) {
            if let bandeau = store.bandeau {
                Text(bandeau)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .kargoGlassCapsule()
                    .padding(.horizontal, 16)
                    .padding(.bottom, 68)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.28), value: store.bandeau)
        .onChange(of: store.colisSelectionnePourDetail, initial: true) { _, newValue in
            if newValue != nil { onglet = 0 }
        }
        .sheet(isPresented: Binding(get: { captureFeuille != nil }, set: { if !$0 { captureFeuille = nil } })) {
            if captureFeuille == "transporteurs" {
                TransporteurPickerSheet(selection: $captureTransporteur)
            } else {
                AjouterColisView()
            }
        }
        .task { await appliquerOngletCapture() }
    }

    /// Uniquement pour les captures CI : --screenshot-tab accueil|carte|reglages|detail|archives|ajouter|transporteurs.
    /// Sans ce flag en ligne de commande, aucun effet pour les utilisateurs.
    private func appliquerOngletCapture() async {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--screenshot-tab"), i + 1 < args.count else { return }
        switch args[i + 1] {
        case "carte": onglet = 1
        case "reglages": onglet = 3
        case "archives": onglet = 2
        case "ajouter":
            onglet = 0
            try? await Task.sleep(for: .milliseconds(600))
            captureFeuille = "ajouter"
        case "transporteurs":
            onglet = 0
            try? await Task.sleep(for: .milliseconds(600))
            captureFeuille = "transporteurs"
        case "detail":
            onglet = 0
            try? await Task.sleep(for: .milliseconds(800))
            if let premier = store.colisActifs.first ?? store.colis.first {
                store.colisSelectionnePourDetail = premier.id
            }
        default: onglet = 0
        }
    }
}
