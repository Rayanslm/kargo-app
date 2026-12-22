import SwiftUI

struct RacineView: View {
    @Environment(KargoStore.self) private var store
    @State private var onglet = 0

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
        .overlay(alignment: .top) {
            if let bandeau = store.bandeau {
                Text(bandeau)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .kargoGlassCapsule()
                    .padding(.top, 8)
                    .padding(.horizontal, 20)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: store.bandeau)
        .onChange(of: store.colisSelectionnePourDetail, initial: true) { _, newValue in
            if newValue != nil { onglet = 0 }
        }
    }
}
