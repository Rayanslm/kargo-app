import SwiftUI
import UIKit

/// Logo de transporteur partagé entre l'app et les extensions WidgetKit.
/// Le cadre extérieur est borné pour préserver les marges de sécurité de la Dynamic Island.
struct CarrierBadge: View {
    let id: String?
    let nom: String
    var compact: Bool = false
    var taille: CGFloat = 30

    private var normalizedID: String {
        (id ?? "").lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private var assetName: String? {
        switch normalizedID {
        case "colissimo": "KargoCarrierColissimo"
        case "laposte", "pickup": "KargoCarrierLaPoste"
        case "chronopost", "shop2shop": "KargoCarrierChronopost"
        case "mondialrelay": "KargoCarrierMondialRelay"
        case "relaiscolis": "KargoCarrierRelaisColis"
        case "dpd": "KargoCarrierDPD"
        case "gls": "KargoCarrierGLS"
        case "ups": "KargoCarrierUPS"
        case "fedex": "KargoCarrierFedEx"
        case "dhl", "dhlexpress", "dhlpaket", "dhlecommerce": "KargoCarrierDHL"
        case "inpost": "KargoCarrierInPost"
        case "amazon", "swiship": "KargoCarrierAmazon"
        case "vintedgo": "KargoCarrierVintedGo"
        case "cainiao": "KargoCarrierCainiao"
        case "colisprive": "KargoCarrierColisPrive"
        case "postnl": "KargoCarrierPostNL"
        case "bpost": "KargoCarrierBPost"
        case "royalmail": "KargoCarrierRoyalMail"
        case "usps": "KargoCarrierUSPS"
        default: nil
        }
    }

    private var accent: Color {
        switch normalizedID {
        case "chronopost", "shop2shop": Color(red: 0.91, green: 0.29, blue: 0.08)
        case "colissimo", "laposte", "pickup", "inpost": Color(red: 0.94, green: 0.72, blue: 0.02)
        case "mondialrelay", "relaiscolis": Color(red: 0.94, green: 0.39, blue: 0.08)
        case "dpd": Color(red: 0.83, green: 0.02, blue: 0.13)
        case "gls": Color(red: 0.05, green: 0.30, blue: 0.55)
        case "ups": Color(red: 0.38, green: 0.22, blue: 0.13)
        case "fedex": Color(red: 0.35, green: 0.16, blue: 0.53)
        case "dhl", "dhlexpress", "dhlpaket", "dhlecommerce": Color(red: 0.84, green: 0.04, blue: 0.10)
        case "amazon", "swiship": Color(red: 0.96, green: 0.53, blue: 0.08)
        case "vintedgo": Color(red: 0.08, green: 0.49, blue: 0.48)
        default: .white.opacity(0.25)
        }
    }

    private var initials: String {
        let words = nom.split(whereSeparator: \\.isWhitespace)
        let value = words.count > 1 ? words.prefix(2).compactMap(\\.first).map(String.init).joined() : String(nom.prefix(2))
        return value.uppercased()
    }

    var body: some View {
        Group {
            if let assetName, UIImage(named: assetName) != nil {
                Image(assetName)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
            } else {
                Image(systemName: "shippingbox.fill")
                    .resizable()
                    .scaledToFit()
                    .padding(compact ? 7 : 5)
                    .foregroundStyle(accent)
                    .overlay(alignment: .bottom) {
                        if !compact {
                            Text(initials)
                                .font(.system(size: 6, weight: .heavy, design: .rounded))
                                .foregroundStyle(accent)
                                .offset(y: 5)
                        }
                    }
            }
        }
        .frame(width: min(max(taille, 28), 32), height: min(max(taille, 28), 32))
        .clipped()
        .accessibilityLabel(nom)
    }
}
