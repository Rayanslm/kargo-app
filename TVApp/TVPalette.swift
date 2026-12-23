import SwiftUI

enum TVPalette {
    static let cobalt = Color(red: 0.30, green: 0.54, blue: 1.00)
    static let indigo = Color(red: 0.48, green: 0.52, blue: 1.00)
    static let emeraude = Color(red: 0.16, green: 0.80, blue: 0.56)
    static let ambre = Color(red: 0.96, green: 0.70, blue: 0.22)
    static let cyan = Color(red: 0.24, green: 0.76, blue: 0.98)
    static let carmin = Color(red: 0.96, green: 0.34, blue: 0.42)

    static let surfaceDark = Color(red: 0.11, green: 0.13, blue: 0.18)
    static let surfaceElevated = Color(red: 0.16, green: 0.19, blue: 0.26)
    static let backdropTop = Color(red: 0.06, green: 0.08, blue: 0.13)
    static let backdropBottom = Color(red: 0.09, green: 0.12, blue: 0.19)

    static func couleurStatut(_ statut: StatutColis) -> Color {
        switch statut {
        case .ordered: return Color(red: 0.54, green: 0.60, blue: 0.70)
        case .shipped: return cobalt
        case .inTransit: return ambre
        case .outForDelivery: return cyan
        case .delivered: return emeraude
        case .exception: return carmin
        }
    }
}

struct TVBackdrop: View {
    var body: some View {
        LinearGradient(
            colors: [TVPalette.backdropTop, TVPalette.backdropBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}
