import Foundation
import SwiftUI

enum CategorieTransporteur: String, CaseIterable, Identifiable {
    case populairesFrance = "Populaires France"
    case france = "Autres France"
    case europe = "Europe"
    case international = "International & Express"
    case asieEcommerce = "E-commerce & Asie"

    var id: String { rawValue }
}

struct GroupeTransporteurs: Identifiable {
    let categorie: CategorieTransporteur
    let items: [Transporteur]
    var id: String { categorie.id }
}

struct Transporteur: Identifiable, Hashable, Codable {
    let id: String
    let nom: String
    let pays: String
    let symbole: String
    let urlTemplate: String

    func url(pour numero: String) -> URL? {
        let code = Transporteur.normaliser(numero)
        let str = urlTemplate.replacingOccurrences(of: "{num}", with: code)
        return URL(string: str)
    }

    static func normaliser(_ raw: String) -> String {
        raw.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    private static let idsPopulairesFrance: Set<String> = [
        "colissimo", "laposte", "chronopost", "mondialrelay",
        "relaiscolis", "colisprive", "shop2shop", "pickup",
        "vintedgo", "dpd", "gls", "amazon",
    ]

    private static let idsAsieEcommerce: Set<String> = [
        "cainiao", "yunexpress", "yanwen", "fourpx", "jtexpress",
        "shein", "temu", "sunyou", "cne", "chinapost", "singpost",
        "sfexpress", "wanb", "ubi", "hongkongpost", "koreapost",
    ]

    var categorie: CategorieTransporteur {
        if Self.idsPopulairesFrance.contains(id) { return .populairesFrance }
        if pays == "FR" { return .france }
        if Self.idsAsieEcommerce.contains(id) { return .asieEcommerce }
        if ["EU", "DE", "GB", "BE", "NL", "ES", "IT", "CH", "AT", "PT", "IE", "SE", "LU", "PL"].contains(pays) {
            return .europe
        }
        return .international
    }

    var couleur: Color {
        switch id {
        case "colissimo", "laposte", "pickup": return .orange
        case "chronopost", "shop2shop": return .blue
        case "mondialrelay": return .pink
        case "relaiscolis": return .mint
        case "colisprive": return .indigo
        case "vintedgo": return .teal
        case "dpd": return .red
        case "gls": return .blue
        case "ups": return .brown
        case "fedex": return .purple
        case "dhl_express", "dhl_paket", "dhl_ecommerce": return .yellow
        case "amazon": return .orange
        case "inpost": return .yellow
        case "cainiao", "yunexpress", "yanwen", "fourpx", "sunyou", "cne", "sfexpress", "wanb", "temu", "shein":
            return .cyan
        default:
            switch categorie {
            case .populairesFrance, .france: return .blue
            case .europe: return .indigo
            case .international: return .purple
            case .asieEcommerce: return .teal
            }
        }
    }

    static func groupes(filtre: String = "") -> [GroupeTransporteurs] {
        let q = filtre.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base: [Transporteur] = q.isEmpty
            ? tous
            : tous.filter {
                $0.nom.lowercased().contains(q)
                    || $0.pays.lowercased().contains(q)
                    || $0.id.lowercased().contains(q)
            }
        return CategorieTransporteur.allCases.compactMap { cat in
            let items = base.filter { $0.categorie == cat }
            return items.isEmpty ? nil : GroupeTransporteurs(categorie: cat, items: items)
        }
    }

    static let tous: [Transporteur] = [
        // --- France ---
        .init(id: "colissimo", nom: "Colissimo", pays: "FR", symbole: "shippingbox.fill", urlTemplate: "https://www.laposte.fr/outils/suivre-vos-envois?code={num}"),
        .init(id: "laposte", nom: "La Poste", pays: "FR", symbole: "envelope.fill", urlTemplate: "https://www.laposte.fr/outils/suivre-vos-envois?code={num}"),
        .init(id: "chronopost", nom: "Chronopost", pays: "FR", symbole: "bolt.fill", urlTemplate: "https://www.chronopost.fr/tracking-no-cms/suivi-page?langue=fr&listeNumerosLT={num}"),
        .init(id: "shop2shop", nom: "Shop2Shop", pays: "FR", symbole: "storefront.circle.fill", urlTemplate: "https://www.chronoshop2shop.fr/fr/suivi-colis?listeNumerosLT={num}"),
        .init(id: "pickup", nom: "Pickup (La Poste)", pays: "FR", symbole: "mappin.circle.fill", urlTemplate: "https://www.laposte.fr/outils/suivre-vos-envois?code={num}"),
        .init(id: "mondialrelay", nom: "Mondial Relay", pays: "FR", symbole: "mappin.and.ellipse", urlTemplate: "https://www.mondialrelay.fr/suivi-de-colis/?numeroExpedition={num}"),
        .init(id: "relaiscolis", nom: "Relais Colis", pays: "FR", symbole: "storefront.fill", urlTemplate: "https://www.relaiscolis.com/suivi-de-colis/?code={num}"),
        .init(id: "colisprive", nom: "Colis Privé", pays: "FR", symbole: "box.truck.fill", urlTemplate: "https://www.colisprive.com/moncolis/pages/detailColis.aspx?numColis={num}"),
        .init(id: "vintedgo", nom: "Vinted Go", pays: "EU", symbole: "bag.fill", urlTemplate: "https://vintedgo.com/fr/tracking/{num}"),
        .init(id: "dpd", nom: "DPD", pays: "EU", symbole: "box.truck.fill", urlTemplate: "https://trace.dpd.fr/fr/trace/{num}"),
        .init(id: "gls", nom: "GLS", pays: "EU", symbole: "shippingbox.circle.fill", urlTemplate: "https://gls-group.com/FR/fr/suivi-colis?match={num}"),
        .init(id: "amazon", nom: "Amazon Logistics", pays: "INT", symbole: "cart.fill", urlTemplate: "https://track.amazon.fr/tracking/{num}"),
        .init(id: "geodis", nom: "Geodis", pays: "FR", symbole: "box.truck.fill", urlTemplate: "https://www.geodis.com/fr/suivi-colis?ref={num}"),
        .init(id: "cchezvous", nom: "Vir / C Chez Vous", pays: "FR", symbole: "house.and.flag.fill", urlTemplate: "https://www.cchezvous.com/suivi-colis/?ref={num}"),
        .init(id: "heppner", nom: "Heppner", pays: "FR", symbole: "truck.box.fill", urlTemplate: "https://www.heppner-group.com/fr/suivi-de-colis/?ref={num}"),
        .init(id: "stuart", nom: "Stuart", pays: "FR", symbole: "bicycle", urlTemplate: "https://stuart.com/fr/"),
        .init(id: "urby", nom: "Urby", pays: "FR", symbole: "leaf.fill", urlTemplate: "https://www.urby.fr/"),

        // --- Europe ---
        .init(id: "inpost", nom: "InPost", pays: "EU", symbole: "lock.square.fill", urlTemplate: "https://inpost.fr/suivi-de-colis?number={num}"),
        .init(id: "bpost", nom: "bpost", pays: "BE", symbole: "shippingbox.fill", urlTemplate: "https://track.bpost.cloud/btr/web/#/search?itemCode={num}"),
        .init(id: "postnl", nom: "PostNL", pays: "NL", symbole: "box.truck.fill", urlTemplate: "https://postnl.nl/tracktrace/?B={num}&D=FR"),
        .init(id: "dhl_paket", nom: "DHL Paket", pays: "DE", symbole: "shippingbox.fill", urlTemplate: "https://www.dhl.de/en/privatkunden/pakete-empfangen/verfolgen.html?piececode={num}"),
        .init(id: "hermes_de", nom: "Hermes DE", pays: "DE", symbole: "shippingbox.fill", urlTemplate: "https://www.myhermes.de/empfangen/sendungsverfolgung/sendungsinformation#{num}"),
        .init(id: "swisspost", nom: "Swiss Post", pays: "CH", symbole: "plus.square.fill", urlTemplate: "https://service.post.ch/ekp-web/ui/entry/shipping/1/parcel/detail?parcelId={num}"),
        .init(id: "royalmail", nom: "Royal Mail", pays: "GB", symbole: "envelope.badge.fill", urlTemplate: "https://www.royalmail.com/track-your-item#/tracking-results/{num}"),
        .init(id: "evri", nom: "Evri / Hermes UK", pays: "GB", symbole: "shippingbox.fill", urlTemplate: "https://www.evri.com/track/parcel/{num}"),
        .init(id: "parcelforce", nom: "Parcelforce", pays: "GB", symbole: "box.truck.fill", urlTemplate: "https://www.parcelforce.com/track-trace?trackNumber={num}"),
        .init(id: "yodel", nom: "Yodel", pays: "GB", symbole: "shippingbox.fill", urlTemplate: "https://www.yodel.co.uk/track/{num}"),
        .init(id: "correos", nom: "Correos", pays: "ES", symbole: "shippingbox.fill", urlTemplate: "https://www.correos.es/es/en/tools/tracker/items?id={num}"),
        .init(id: "correos_express", nom: "Correos Express", pays: "ES", symbole: "bolt.fill", urlTemplate: "https://s.correosexpress.com/c?n={num}"),
        .init(id: "seur", nom: "SEUR", pays: "ES", symbole: "box.truck.fill", urlTemplate: "https://www.seur.com/livetracking/?segOnlineIdentificador={num}"),
        .init(id: "mrw", nom: "MRW", pays: "ES", symbole: "truck.box.fill", urlTemplate: "https://www.mrw.es/seguimiento_envios/MRW_resultados_consultas.asp?modo=nacional&envio={num}"),
        .init(id: "nacex", nom: "Nacex", pays: "ES", symbole: "shippingbox.fill", urlTemplate: "https://www.nacex.es/irSeguimiento.do?agencia_origen=&numero_albaran={num}"),
        .init(id: "poste_italiane", nom: "Poste Italiane", pays: "IT", symbole: "shippingbox.fill", urlTemplate: "https://www.poste.it/cerca/index.html#/risultati-spedizioni/{num}"),
        .init(id: "brt", nom: "BRT (Bartolini)", pays: "IT", symbole: "box.truck.fill", urlTemplate: "https://vas.brt.it/vas/sped_det_show.hsm?referer=sped_numspe_par.htm&Nspediz={num}"),
        .init(id: "sda", nom: "SDA Express", pays: "IT", symbole: "shippingbox.fill", urlTemplate: "https://www.sda.it/wps/portal/Servizi_online/dettaglio-spedizione?locale=en&tracing.letteraVettura={num}"),
        .init(id: "packeta", nom: "Packeta / Zásilkovna", pays: "EU", symbole: "lock.square.fill", urlTemplate: "https://tracking.packeta.com/fr/?id={num}"),
        .init(id: "postnord", nom: "PostNord", pays: "SE", symbole: "shippingbox.fill", urlTemplate: "https://tracking.postnord.com/tracking.html?id={num}"),
        .init(id: "austrian_post", nom: "Österreichische Post", pays: "AT", symbole: "envelope.fill", urlTemplate: "https://www.post.at/en/s/track-and-trace-search?pnum1={num}"),
        .init(id: "ctt", nom: "CTT (Portugal)", pays: "PT", symbole: "envelope.fill", urlTemplate: "https://www.ctt.pt/feapl_2/app/open/objectSearch/objectSearch.jspx?objects={num}"),
        .init(id: "anpost", nom: "An Post", pays: "IE", symbole: "envelope.fill", urlTemplate: "https://www.anpost.com/Post-Parcels/Track/History?item={num}"),
        .init(id: "post_lu", nom: "POST Luxembourg", pays: "LU", symbole: "envelope.fill", urlTemplate: "https://www.trackandtrace.lu/homepage.htm?id={num}"),
        .init(id: "poczta_polska", nom: "Poczta Polska", pays: "PL", symbole: "envelope.fill", urlTemplate: "https://emonitoring.poczta-polska.pl/?numer={num}"),
        .init(id: "tnt", nom: "TNT", pays: "EU", symbole: "bolt.circle.fill", urlTemplate: "https://www.tnt.com/express/fr_fr/site/outils-expedition/suivi.html?searchType=CON&cons={num}"),
        .init(id: "schenker", nom: "DB Schenker", pays: "EU", symbole: "ferry.fill", urlTemplate: "https://www.dbschenker.com/app/tracking-public/?refNumber={num}"),
        .init(id: "spring_gds", nom: "Spring GDS", pays: "EU", symbole: "globe.europe.africa.fill", urlTemplate: "https://www.mailingtechnology.com/tracking/?tn={num}"),

        // --- International / Express ---
        .init(id: "ups", nom: "UPS", pays: "INT", symbole: "truck.box.fill", urlTemplate: "https://www.ups.com/track?loc=fr_FR&tracknum={num}"),
        .init(id: "fedex", nom: "FedEx", pays: "INT", symbole: "airplane", urlTemplate: "https://www.fedex.com/fedextrack/?trknbr={num}"),
        .init(id: "dhl_express", nom: "DHL Express", pays: "INT", symbole: "airplane.departure", urlTemplate: "https://www.dhl.com/fr-fr/home/tracking.html?tracking-id={num}"),
        .init(id: "dhl_ecommerce", nom: "DHL eCommerce", pays: "INT", symbole: "globe", urlTemplate: "https://webtrack.dhlglobalmail.com/?trackingnumber={num}"),
        .init(id: "aramex", nom: "Aramex", pays: "INT", symbole: "airplane.circle.fill", urlTemplate: "https://www.aramex.com/track/results?ShipmentNumber={num}"),
        .init(id: "usps", nom: "USPS", pays: "US", symbole: "flag.fill", urlTemplate: "https://tools.usps.com/go/TrackConfirmAction?tLabels={num}"),
        .init(id: "canadapost", nom: "Canada Post", pays: "CA", symbole: "shippingbox.fill", urlTemplate: "https://www.canadapost-postescanada.ca/track-reperage/en#/search?searchFor={num}"),
        .init(id: "purolator", nom: "Purolator", pays: "CA", symbole: "box.truck.fill", urlTemplate: "https://www.purolator.com/en/shipping/tracker?pin={num}"),
        .init(id: "auspost", nom: "Australia Post", pays: "AU", symbole: "globe.asia.australia.fill", urlTemplate: "https://auspost.com.au/mypost/track/#/details/{num}"),
        .init(id: "japanpost", nom: "Japan Post", pays: "JP", symbole: "envelope.fill", urlTemplate: "https://trackings.post.japanpost.jp/services/srv/search/?requestNo1={num}&locale=en"),
        .init(id: "landmark", nom: "Landmark Global", pays: "INT", symbole: "globe", urlTemplate: "https://track.landmarkglobal.com/?trck={num}"),
        .init(id: "asendia", nom: "Asendia", pays: "INT", symbole: "globe", urlTemplate: "https://a1.asendiausa.com/tracking/?trackingnumber={num}"),

        // --- E-commerce & Asie ---
        .init(id: "cainiao", nom: "Cainiao", pays: "CN", symbole: "globe.asia.australia.fill", urlTemplate: "https://global.cainiao.com/detail.htm?mailNoList={num}"),
        .init(id: "yunexpress", nom: "YunExpress", pays: "CN", symbole: "airplane.circle.fill", urlTemplate: "https://www.yuntrack.com/Track/Detail?id={num}"),
        .init(id: "yanwen", nom: "Yanwen", pays: "CN", symbole: "globe", urlTemplate: "https://track.yw56.com.cn/en/querydel?nums={num}"),
        .init(id: "fourpx", nom: "4PX", pays: "CN", symbole: "cube.box.fill", urlTemplate: "https://track.4px.com/#/result/0/{num}"),
        .init(id: "sunyou", nom: "SunYou", pays: "CN", symbole: "shippingbox.fill", urlTemplate: "https://www.sypost.net/search?orderNo={num}"),
        .init(id: "cne", nom: "CNE Express", pays: "CN", symbole: "airplane", urlTemplate: "https://www.cne.com/en/tracking?no={num}"),
        .init(id: "chinapost", nom: "China Post", pays: "CN", symbole: "envelope.fill", urlTemplate: "https://www.17track.net/fr/track?nums={num}"),
        .init(id: "singpost", nom: "Singapore Post", pays: "SG", symbole: "envelope.fill", urlTemplate: "https://www.singpost.com/track-items?tracking_number={num}"),
        .init(id: "sfexpress", nom: "SF Express", pays: "CN", symbole: "bolt.fill", urlTemplate: "https://www.sf-international.com/us/en/dynamic_function/waybill/#search/bill-number/{num}"),
        .init(id: "wanb", nom: "Wanb Express", pays: "CN", symbole: "shippingbox.fill", urlTemplate: "https://www.wanbexpress.com/tracking?trackingNumber={num}"),
        .init(id: "jtexpress", nom: "J&T Express", pays: "CN", symbole: "shippingbox.fill", urlTemplate: "https://www.jtexpress.com/trajectoryQuery?waybillNo={num}"),
        .init(id: "shein", nom: "Shein Logistics", pays: "CN", symbole: "tshirt.fill", urlTemplate: "https://www.17track.net/fr/track?nums={num}"),
        .init(id: "temu", nom: "Temu / GOFO Express", pays: "CN", symbole: "bag.fill", urlTemplate: "https://www.17track.net/fr/track?nums={num}"),
        .init(id: "ubi", nom: "UBI Smart Parcel", pays: "CN", symbole: "cube.box.fill", urlTemplate: "https://www.17track.net/fr/track?nums={num}"),
        .init(id: "hongkongpost", nom: "Hong Kong Post", pays: "HK", symbole: "envelope.fill", urlTemplate: "https://webapp.hongkongpost.hk/en/mail_tracking/index.html?item={num}"),
        .init(id: "koreapost", nom: "Korea Post", pays: "KR", symbole: "envelope.fill", urlTemplate: "https://service.epost.go.kr/trace.RetrieveEmsRigiTraceList.comm?POST_CODE={num}"),
    ]

    static let inconnu = Transporteur(
        id: "other",
        nom: "Autre transporteur",
        pays: "INT",
        symbole: "shippingbox",
        urlTemplate: "https://www.17track.net/fr/track?nums={num}"
    )

    static func trouver(_ id: String?) -> Transporteur {
        guard let id = id?.lowercased() else { return inconnu }
        return tous.first { $0.id == id } ?? inconnu
    }

    private static let prefixesChronopost: Set<String> = [
        "XT", "XR", "XW", "XS", "XL", "XA", "XB", "XC", "XD", "XE", "XF", "XG",
        "XH", "XI", "XJ", "XK", "XM", "XN", "XO", "XP", "XQ", "XY", "XZ", "ET", "EX",
    ]

    static func detecter(_ raw: String) -> Transporteur {
        let code = normaliser(raw)
        guard code.count >= 8 else { return inconnu }

        if code.range(of: "^[A-Z]{2}\\d{9}FR$", options: .regularExpression) != nil {
            let prefix = String(code.prefix(2))
            return trouver(prefixesChronopost.contains(prefix) ? "chronopost" : "colissimo")
        }

        // Miroir exact de serveur/carriers.py (_ORDERED_RULES)
        let regles: [(String, String)] = [
            ("ups", "^1Z[0-9A-Z]{16}$"),
            ("ups", "^T\\d{10}$"),
            ("chronopost", "^(XT|XR|XW|XS|XL|XA|XB|XC|XD|XE|XF|XG|XH|XI|XJ|XK|XM|XN|XO|XP|XQ|XY|XZ|ET|EX)\\d{9}[A-Z]{2}$"),
            ("chronopost", "^FR\\d{11}[A-Z]{2}$"),
            ("shop2shop", "^S2S\\d{9,14}$"),
            ("shop2shop", "^2S\\d{11,13}$"),
            ("pickup", "^PU\\d{9,14}$"),
            ("pickup", "^PKP\\d{8,14}$"),
            ("amazon", "^TBA\\d{12}$"),
            ("amazon", "^TBC\\d{12}$"),
            ("amazon", "^TBM\\d{12}$"),
            ("amazon", "^FR[A-Z0-9]{10,12}$"),
            ("yunexpress", "^YT\\d{16}$"),
            ("yunexpress", "^YUN\\d{14,18}$"),
            ("cainiao", "^LP\\d{14,18}$"),
            ("cainiao", "^[A-Z]{2}FR\\d{10,16}[A-Z]{0,3}$"),
            ("cainiao", "^(AE|AL|UF|ZY)\\d{12,18}[A-Z]{0,2}$"),
            ("cainiao", "^LP\\d{10,13}$"),
            ("cainiao", "^CNG?\\d{12,18}$"),
            ("cainiao", "^CNFR\\d{10,16}$"),
            ("cainiao", "^CN[A-Z]{2}\\d{10,16}$"),
            ("cainiao", "^CAINIAO\\d{8,}$"),
            ("cainiao", "^S\\d{15,18}$"),
            ("yanwen", "^YW\\d{12,18}$"),
            ("yanwen", "^UV\\d{9}UZ$"),
            ("yanwen", "^UD\\d{9}NL$"),
            ("yanwen", "^VR\\d{9}YP$"),
            ("sunyou", "^SY[A-Z]{1,2}\\d{9,12}$"),
            ("sunyou", "^SY\\d{11,14}$"),
            ("cne", "^3A5V\\d{9,12}$"),
            ("cne", "^CNE\\d{10,16}$"),
            ("sfexpress", "^SF\\d{12,15}$"),
            ("wanb", "^WNBAA\\d{10,14}$"),
            ("wanb", "^WB\\d{12,16}$"),
            ("temu", "^GF\\d{12,18}$"),
            ("temu", "^GOFO\\d{10,16}$"),
            ("temu", "^TEMU\\d{8,16}$"),
            ("ubi", "^UBI\\d{10,16}$"),
            ("colissimo", "^[6789][A-Z]\\d{11}$"),
            ("colissimo", "^C[A-Z]\\d{9}FR$"),
            ("fourpx", "^4PX\\d{12,18}$"),
            ("fourpx", "^F\\d{15,18}$"),
            ("laposte", "^3S\\d{11}$"),
            ("postnl", "^3S(?!\\d{11}$)[A-Z0-9]{11,16}$"),
            ("postnl", "^[A-Z]{2}\\d{9}NL$"),
            ("dhl_ecommerce", "^GM\\d{16,20}$"),
            ("dhl_ecommerce", "^(LX|RX)\\d{9}DE$"),
            ("usps", "^(94|93|92|95)\\d{18,20}$"),
            ("usps", "^[A-Z]{2}\\d{9}US$"),
            ("parcelforce", "^PF\\d{9,14}$"),
            ("parcelforce", "^PB[A-Z]{2}\\d{9,11}$"),
            ("parcelforce", "^[A-Z]{2}\\d{7}GB$"),
            ("royalmail", "^[A-Z]{2}\\d{9}GB$"),
            ("yodel", "^JD00022\\d{11,13}$"),
            ("yodel", "^YDL\\d{10,14}$"),
            ("bpost", "^3232\\d{18,22}$"),
            ("bpost", "^[A-Z]{2}\\d{9}BE$"),
            ("correos", "^[A-Z]{2}\\d{9}ES$"),
            ("correos", "^PQ\\d{18,22}$"),
            ("poste_italiane", "^[A-Z]{2}\\d{9}IT$"),
            ("swisspost", "^99\\d{16}$"),
            ("swisspost", "^[A-Z]{2}\\d{9}CH$"),
            ("canadapost", "^[A-Z]{2}\\d{9}CA$"),
            ("austrian_post", "^[A-Z]{2}\\d{9}AT$"),
            ("austrian_post", "^10\\d{20}$"),
            ("ctt", "^[A-Z]{2}\\d{9}PT$"),
            ("anpost", "^[A-Z]{2}\\d{9}IE$"),
            ("postnord", "^[A-Z]{2}\\d{9}(SE|DK|NO)$"),
            ("post_lu", "^[A-Z]{2}\\d{9}LU$"),
            ("poczta_polska", "^[A-Z]{2}\\d{9}PL$"),
            ("auspost", "^[A-Z]{2}\\d{9}AU$"),
            ("japanpost", "^[A-Z]{2}\\d{9}JP$"),
            ("chinapost", "^[A-Z]{2}\\d{9}CN$"),
            ("singpost", "^[A-Z]{2}\\d{9}SG$"),
            ("hongkongpost", "^[A-Z]{2}\\d{9}HK$"),
            ("koreapost", "^[A-Z]{2}\\d{9}KR$"),
            ("evri", "^H0[0-9A-Z]{14}$"),
            ("evri", "^T00[0-9A-Z]{13}$"),
            ("hermes_de", "^HERMES\\d{8,14}$"),
            ("hermes_de", "^H\\d{17,19}$"),
            ("vintedgo", "^VG[0-9A-Z]{8,16}$"),
            ("vintedgo", "^VINT[0-9A-Z]{6,14}$"),
            ("dhl_paket", "^0034\\d{16}$"),
            ("dhl_paket", "^C[YL]\\d{9}DE$"),
            ("dhl_express", "^J{1,2}D\\d{18}$"),
            ("gls", "^Z\\d{7,10}$"),
            ("inpost", "^6\\d{23}$"),
            ("inpost", "^IP\\d{10,16}$"),
            ("shein", "^SH[A-Z]{0,2}\\d{12,16}$"),
            ("shein", "^G\\d{13,15}$"),
            ("jtexpress", "^JT\\d{12,16}$"),
            ("jtexpress", "^63\\d{13,15}$"),
            ("colisprive", "^[QC]\\d{11}$"),
            ("colisprive", "^5\\d{16}$"),
            ("relaiscolis", "^[A-Z]{1,2}\\d{8,10}RC$"),
            ("relaiscolis", "^RC\\d{8,12}$"),
            ("relaiscolis", "^\\d{10}[A-Z]{2}$"),
            ("landmark", "^LTN\\d{8,12}N\\d?$"),
            ("asendia", "^A[A-Z]\\d{9,14}AS$"),
            ("asendia", "^ASE\\d{10,16}$"),
            ("spring_gds", "^SPR\\d{10,16}$"),
            ("packeta", "^PKT\\d{8,14}$"),
            ("packeta", "^P\\d{10}Z$"),
            ("seur", "^SEUR\\d{8,14}$"),
            ("mrw", "^MRW\\d{8,14}$"),
            ("correos_express", "^CEX\\d{10,16}$"),
            ("correos_express", "^323\\d{13}$"),
            ("nacex", "^NX\\d{10,14}$"),
            ("brt", "^BRT\\d{10,16}$"),
            ("sda", "^SDA\\d{10,14}$"),
            ("sda", "^28\\d{11}$"),
            ("aramex", "^ARX\\d{9,14}$"),
            ("purolator", "^PUR\\d{9,14}$"),
            ("purolator", "^329\\d{9}$"),
            ("cchezvous", "^CCV\\d{8,14}$"),
            ("cchezvous", "^VIR\\d{8,14}$"),
            ("heppner", "^HEP\\d{8,14}$"),
            ("stuart", "^STU\\d{8,14}$"),
            ("urby", "^URB\\d{8,14}$"),
            ("vintedgo", "^H\\d{10,16}$"),
            ("fedex", "^DT\\d{12}$"),
            ("schenker", "^DB[A-Z0-9]{8,14}$"),
            ("schenker", "^SCH\\d{8,14}$"),
            ("mondialrelay", "^MR\\d{8,10}$"),
            ("tnt", "^GE\\d{9}WW$"),
            ("geodis", "^(?:GEO|GD)[A-Z0-9]{7,14}$"),
            ("geodis", "^320\\d{9,13}$"),
            ("laposte", "^(1K|1H|1D|2C|2K|2L|3C|3D|3K|3S|4G|4N|5A|5B|5C|5D|5K|5R)\\d{11}$"),
            ("laposte", "^\\d[A-Z]\\d{11}$"),
            ("laposte", "^[A-Z]{2}\\d{9}[A-Z]{2}$"),
            ("dhl_express", "^\\d{10}$"),
            ("gls", "^\\d{11}$"),
            ("dpd", "^\\d{14}$"),
            ("fedex", "^\\d{12}$"),
            ("fedex", "^\\d{15}$"),
            ("fedex", "^\\d{20}$"),
            ("schenker", "^\\d{18}$"),
            ("tnt", "^\\d{9}$"),
            ("mondialrelay", "^\\d{8}$"),
            ("geodis", "^[A-Z]{2}\\d{10,12}$"),
        ]

        for (id, pattern) in regles {
            if code.range(of: pattern, options: .regularExpression) != nil {
                return trouver(id)
            }
        }
        return inconnu
    }

    static func extraireDepuisTexteOuURL(_ raw: String) -> (numero: String, transporteurId: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://"),
              let components = URLComponents(string: trimmed)
        else {
            let num = normaliser(trimmed)
            let det = detecter(num)
            return (num, det.id != "other" ? det.id : nil)
        }

        let host = (components.host ?? "").lowercased()
        let hostMap: [(String, String)] = [
            ("chronoshop2shop", "shop2shop"),
            ("chronopost", "chronopost"),
            ("laposte.fr", "colissimo"),
            ("mondialrelay", "mondialrelay"),
            ("relaiscolis", "relaiscolis"),
            ("colisprive", "colisprive"),
            ("cchezvous", "cchezvous"),
            ("heppner", "heppner"),
            ("stuart.com", "stuart"),
            ("urby.fr", "urby"),
            ("dpd.", "dpd"),
            ("gls-group", "gls"),
            ("ups.com", "ups"),
            ("fedex.com", "fedex"),
            ("dhlglobalmail", "dhl_ecommerce"),
            ("dhl.de", "dhl_paket"),
            ("dhl.", "dhl_express"),
            ("amazon.", "amazon"),
            ("vintedgo", "vintedgo"),
            ("cainiao", "cainiao"),
            ("yuntrack", "yunexpress"),
            ("yw56", "yanwen"),
            ("4px", "fourpx"),
            ("sypost", "sunyou"),
            ("cne.com", "cne"),
            ("sf-international", "sfexpress"),
            ("sf-express", "sfexpress"),
            ("wanbexpress", "wanb"),
            ("jtexpress", "jtexpress"),
            ("inpost", "inpost"),
            ("bpost", "bpost"),
            ("postnl", "postnl"),
            ("evri", "evri"),
            ("myhermes.de", "hermes_de"),
            ("parcelforce", "parcelforce"),
            ("yodel.co.uk", "yodel"),
            ("tnt.com", "tnt"),
            ("geodis", "geodis"),
            ("dbschenker", "schenker"),
            ("correosexpress", "correos_express"),
            ("correos", "correos"),
            ("seur.com", "seur"),
            ("mrw.es", "mrw"),
            ("nacex.es", "nacex"),
            ("poste.it", "poste_italiane"),
            ("brt.it", "brt"),
            ("sda.it", "sda"),
            ("packeta", "packeta"),
            ("postnord", "postnord"),
            ("post.at", "austrian_post"),
            ("ctt.pt", "ctt"),
            ("anpost", "anpost"),
            ("trackandtrace.lu", "post_lu"),
            ("poczta-polska", "poczta_polska"),
            ("post.ch", "swisspost"),
            ("canadapost", "canadapost"),
            ("purolator", "purolator"),
            ("royalmail", "royalmail"),
            ("usps", "usps"),
            ("aramex", "aramex"),
            ("auspost", "auspost"),
            ("japanpost", "japanpost"),
            ("landmarkglobal", "landmark"),
            ("asendia", "asendia"),
            ("mailingtechnology", "spring_gds"),
            ("singpost", "singpost"),
            ("hongkongpost", "hongkongpost"),
            ("epost.go.kr", "koreapost"),
        ]
        let hint = hostMap.first(where: { host.contains($0.0) })?.1

        let paramKeys: Set<String> = [
            "code", "tracking", "tracking-id", "trackingnumber", "tracking_number",
            "tracknum", "trknbr", "numeroexpedition", "listenumeroslt", "mailnolist",
            "mailnos", "match", "number", "ref", "refnumber", "itemcode", "piececode",
            "nums", "tlabels", "id", "parcelid", "numcolis", "cons", "b", "pin",
            "shipmentnumber", "orderno", "no", "trck", "tn", "n", "objects", "item", "numer",
        ]
        if let items = components.queryItems {
            for item in items {
                if paramKeys.contains(item.name.lowercased()), let val = item.value {
                    let firstPart = val.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " }).first.map(String.init) ?? val
                    let candidate = normaliser(firstPart)
                    if candidate.count >= 6 {
                        let detected = detecter(candidate)
                        return (candidate, detected.id != "other" ? detected.id : hint)
                    }
                }
            }
        }

        let pathMarkers = ["tracking", "trace", "parcel", "suivi", "detail", "risultati-spedizioni", "idships", "track"]
        let segments = components.path.split(separator: "/").map(String.init)
        for (idx, seg) in segments.enumerated() {
            if pathMarkers.contains(seg.lowercased()), idx + 1 < segments.count {
                let candidate = normaliser(segments[idx + 1])
                if candidate.count >= 6 && candidate.contains(where: \.isNumber) {
                    let detected = detecter(candidate)
                    return (candidate, detected.id != "other" ? detected.id : hint)
                }
            }
        }
        if let last = segments.last {
            let candidate = normaliser(last)
            if candidate.count >= 8 && candidate.contains(where: \.isNumber) {
                let detected = detecter(candidate)
                return (candidate, detected.id != "other" ? detected.id : hint)
            }
        }

        return (normaliser(trimmed), hint)
    }
}
