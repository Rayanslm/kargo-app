import Foundation
import SwiftUI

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

    static let tous: [Transporteur] = [
        .init(id: "colissimo", nom: "Colissimo", pays: "FR", symbole: "shippingbox.fill", urlTemplate: "https://www.laposte.fr/outils/suivre-vos-envois?code={num}"),
        .init(id: "laposte", nom: "La Poste", pays: "FR", symbole: "envelope.fill", urlTemplate: "https://www.laposte.fr/outils/suivre-vos-envois?code={num}"),
        .init(id: "chronopost", nom: "Chronopost", pays: "FR", symbole: "bolt.fill", urlTemplate: "https://www.chronopost.fr/tracking-no-cms/suivi-page?langue=fr&listeNumerosLT={num}"),
        .init(id: "mondialrelay", nom: "Mondial Relay", pays: "FR", symbole: "mappin.and.ellipse", urlTemplate: "https://www.mondialrelay.fr/suivi-de-colis/?numeroExpedition={num}"),
        .init(id: "relaiscolis", nom: "Relais Colis", pays: "FR", symbole: "storefront.fill", urlTemplate: "https://www.relaiscolis.com/suivi-de-colis/?code={num}"),
        .init(id: "colisprive", nom: "Colis Privé", pays: "FR", symbole: "box.truck.fill", urlTemplate: "https://www.colisprive.com/moncolis/pages/detailColis.aspx?numColis={num}"),
        .init(id: "dpd", nom: "DPD", pays: "EU", symbole: "box.truck.fill", urlTemplate: "https://trace.dpd.fr/fr/trace/{num}"),
        .init(id: "gls", nom: "GLS", pays: "EU", symbole: "shippingbox.circle.fill", urlTemplate: "https://gls-group.com/FR/fr/suivi-colis?match={num}"),
        .init(id: "ups", nom: "UPS", pays: "INT", symbole: "truck.box.fill", urlTemplate: "https://www.ups.com/track?loc=fr_FR&tracknum={num}"),
        .init(id: "fedex", nom: "FedEx", pays: "INT", symbole: "airplane", urlTemplate: "https://www.fedex.com/fedextrack/?trknbr={num}"),
        .init(id: "dhl_express", nom: "DHL Express", pays: "INT", symbole: "airplane.departure", urlTemplate: "https://www.dhl.com/fr-fr/home/tracking.html?tracking-id={num}"),
        .init(id: "dhl_paket", nom: "DHL Paket", pays: "DE", symbole: "shippingbox.fill", urlTemplate: "https://www.dhl.de/en/privatkunden/pakete-empfangen/verfolgen.html?piececode={num}"),
        .init(id: "amazon", nom: "Amazon Logistics", pays: "INT", symbole: "cart.fill", urlTemplate: "https://track.amazon.fr/tracking/{num}"),
        .init(id: "vintedgo", nom: "Vinted Go", pays: "EU", symbole: "bag.fill", urlTemplate: "https://vintedgo.com/fr/tracking/{num}"),
        .init(id: "cainiao", nom: "Cainiao", pays: "CN", symbole: "globe.asia.australia.fill", urlTemplate: "https://global.cainiao.com/detail.htm?mailNoList={num}"),
        .init(id: "yunexpress", nom: "YunExpress", pays: "CN", symbole: "airplane.circle.fill", urlTemplate: "https://www.yuntrack.com/Track/Detail?id={num}"),
        .init(id: "yanwen", nom: "Yanwen", pays: "CN", symbole: "globe", urlTemplate: "https://track.yw56.com.cn/en/querydel?nums={num}"),
        .init(id: "fourpx", nom: "4PX", pays: "CN", symbole: "cube.box.fill", urlTemplate: "https://track.4px.com/#/result/0/{num}"),
        .init(id: "jtexpress", nom: "J&T Express", pays: "CN", symbole: "shippingbox.fill", urlTemplate: "https://www.jtexpress.com/trajectoryQuery?waybillNo={num}"),
        .init(id: "shein", nom: "Shein Logistics", pays: "CN", symbole: "tshirt.fill", urlTemplate: "https://www.17track.net/fr/track?nums={num}"),
        .init(id: "usps", nom: "USPS", pays: "US", symbole: "flag.fill", urlTemplate: "https://tools.usps.com/go/TrackConfirmAction?tLabels={num}"),
        .init(id: "royalmail", nom: "Royal Mail", pays: "GB", symbole: "envelope.badge.fill", urlTemplate: "https://www.royalmail.com/track-your-item#/tracking-results/{num}"),
        .init(id: "bpost", nom: "bpost", pays: "BE", symbole: "shippingbox.fill", urlTemplate: "https://track.bpost.cloud/btr/web/#/search?itemCode={num}"),
        .init(id: "postnl", nom: "PostNL", pays: "NL", symbole: "box.truck.fill", urlTemplate: "https://postnl.nl/tracktrace/?B={num}&D=FR"),
        .init(id: "inpost", nom: "InPost", pays: "EU", symbole: "lock.square.fill", urlTemplate: "https://inpost.fr/suivi-de-colis?number={num}"),
        .init(id: "evri", nom: "Evri / Hermes", pays: "GB", symbole: "shippingbox.fill", urlTemplate: "https://www.evri.com/track/parcel/{num}"),
        .init(id: "tnt", nom: "TNT", pays: "EU", symbole: "bolt.circle.fill", urlTemplate: "https://www.tnt.com/express/fr_fr/site/outils-expedition/suivi.html?searchType=CON&cons={num}"),
        .init(id: "geodis", nom: "Geodis", pays: "FR", symbole: "box.truck.fill", urlTemplate: "https://www.geodis.com/fr/suivi-colis?ref={num}"),
        .init(id: "schenker", nom: "DB Schenker", pays: "EU", symbole: "ferry.fill", urlTemplate: "https://www.dbschenker.com/app/tracking-public/?refNumber={num}"),
        .init(id: "correos", nom: "Correos", pays: "ES", symbole: "shippingbox.fill", urlTemplate: "https://www.correos.es/es/en/tools/tracker/items?id={num}"),
        .init(id: "poste_italiane", nom: "Poste Italiane", pays: "IT", symbole: "shippingbox.fill", urlTemplate: "https://www.poste.it/cerca/index.html#/risultati-spedizioni/{num}"),
        .init(id: "swisspost", nom: "Swiss Post", pays: "CH", symbole: "plus.square.fill", urlTemplate: "https://service.post.ch/ekp-web/ui/entry/shipping/1/parcel/detail?parcelId={num}"),
        .init(id: "canadapost", nom: "Canada Post", pays: "CA", symbole: "shippingbox.fill", urlTemplate: "https://www.canadapost-postescanada.ca/track-reperage/en#/search?searchFor={num}"),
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
            ("amazon", "^TBA\\d{12}$"),
            ("amazon", "^TBC\\d{12}$"),
            ("amazon", "^TBM\\d{12}$"),
            ("amazon", "^FR[A-Z0-9]{10,12}$"),
            ("yunexpress", "^YT\\d{16}$"),
            ("yunexpress", "^YUN\\d{14,18}$"),
            ("cainiao", "^LP\\d{14,18}$"),
            ("cainiao", "^CNFR\\d{10,16}$"),
            ("cainiao", "^CN[A-Z]{2}\\d{10,16}$"),
            ("cainiao", "^CAINIAO\\d{8,}$"),
            ("cainiao", "^S\\d{15,18}$"),
            ("yanwen", "^YW\\d{12,18}$"),
            ("yanwen", "^UV\\d{9}UZ$"),
            ("yanwen", "^UD\\d{9}NL$"),
            ("yanwen", "^VR\\d{9}YP$"),
            ("colissimo", "^[6789][A-Z]\\d{11}$"),
            ("colissimo", "^C[A-Z]\\d{9}FR$"),
            ("fourpx", "^4PX\\d{12,18}$"),
            ("fourpx", "^F\\d{15,18}$"),
            ("postnl", "^3S[A-Z0-9]{11,16}$"),
            ("postnl", "^[A-Z]{2}\\d{9}NL$"),
            ("usps", "^(94|93|92|95)\\d{18,20}$"),
            ("usps", "^[A-Z]{2}\\d{9}US$"),
            ("royalmail", "^[A-Z]{2}\\d{9}GB$"),
            ("bpost", "^3232\\d{18,22}$"),
            ("bpost", "^[A-Z]{2}\\d{9}BE$"),
            ("correos", "^[A-Z]{2}\\d{9}ES$"),
            ("correos", "^PQ\\d{18,22}$"),
            ("poste_italiane", "^[A-Z]{2}\\d{9}IT$"),
            ("swisspost", "^99\\d{16}$"),
            ("swisspost", "^[A-Z]{2}\\d{9}CH$"),
            ("canadapost", "^[A-Z]{2}\\d{9}CA$"),
            ("evri", "^H0[0-9A-Z]{14}$"),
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
            ("relaiscolis", "^5\\d{13}$"),
            ("mondialrelay", "^MR\\d{8,10}$"),
            ("tnt", "^GE\\d{9}WW$"),
            ("fedex", "^DT\\d{12}$"),
            ("schenker", "^DE\\d{10,16}$"),
            ("schenker", "^DBS[A-Z0-9]{8,14}$"),
            ("schenker", "^SC\\d{8,14}$"),
            ("geodis", "^(?:GEO|GD)[A-Z0-9]{7,14}$"),
            ("geodis", "^320\\d{9,13}$"),
            ("vintedgo", "^H[1-9]\\d{9,15}$"),
            ("evri", "^\\d{16}$"),
            ("dpd", "^\\d{14}[A-Z]?$"),
            ("fedex", "^\\d{15}$"),
            ("fedex", "^\\d{20}$"),
            ("fedex", "^\\d{12}$"),
            ("gls", "^\\d{11}$"),
            ("dhl_express", "^\\d{10}$"),
            ("laposte", "^[A-Z]{2}\\d{9}[A-Z]{2}$"),
            ("laposte", "^(1K|1H|1D|2C|2K|2L|3C|3D|3K|3S|4G|4N|5A|5B|5C|5D|5K|5R)\\d{11}$"),
            ("laposte", "^\\d[A-Z]\\d{11}$"),
            ("mondialrelay", "^\\d{8}$"),
            ("tnt", "^\\d{9}$"),
            ("geodis", "^[A-Z]{2}\\d{10,12}$"),
        ]

        for (id, pattern) in regles {
            if code.range(of: pattern, options: .regularExpression) != nil {
                return trouver(id)
            }
        }
        return inconnu
    }

    /// Extrait automatiquement le numéro de suivi et un indice transporteur si la chaîne collée ou scannée est une URL.
    static func extraireDepuisTexteOuURL(_ raw: String) -> (numero: String, transporteurId: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://"),
              let components = URLComponents(string: trimmed) else {
            return (normaliser(trimmed), nil)
        }

        let host = (components.host ?? "").lowercased()
        let hostMap: [(String, String)] = [
            ("chronopost", "chronopost"),
            ("laposte.fr", "colissimo"),
            ("mondialrelay", "mondialrelay"),
            ("relaiscolis", "relaiscolis"),
            ("colisprive", "colisprive"),
            ("dpd.", "dpd"),
            ("gls-group", "gls"),
            ("ups.com", "ups"),
            ("fedex.com", "fedex"),
            ("dhl.de", "dhl_paket"),
            ("dhl.", "dhl_express"),
            ("amazon.", "amazon"),
            ("vintedgo", "vintedgo"),
            ("cainiao", "cainiao"),
            ("yuntrack", "yunexpress"),
            ("yw56", "yanwen"),
            ("4px", "fourpx"),
            ("jtexpress", "jtexpress"),
            ("inpost", "inpost"),
            ("bpost", "bpost"),
            ("postnl", "postnl"),
            ("evri", "evri"),
            ("tnt.com", "tnt"),
            ("geodis", "geodis"),
            ("dbschenker", "schenker"),
            ("correos", "correos"),
            ("poste.it", "poste_italiane"),
            ("post.ch", "swisspost"),
            ("canadapost", "canadapost"),
            ("royalmail", "royalmail"),
            ("usps", "usps"),
        ]
        let hint = hostMap.first(where: { host.contains($0.0) })?.1

        let paramKeys: Set<String> = [
            "code", "tracking", "tracking-id", "trackingnumber", "tracking_number",
            "tracknum", "trknbr", "numeroexpedition", "listenumeroslt", "mailnolist",
            "mailnos", "match", "number", "ref", "refnumber", "itemcode", "piececode",
            "nums", "tlabels", "id", "parcelid", "numcolis", "cons", "b",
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

        let pathMarkers = ["tracking", "trace", "parcel", "suivi", "detail", "risultati-spedizioni", "idships"]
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
