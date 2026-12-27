import Foundation

/// Moteur de suivi multi-transporteurs autonome Kargo 2.0 (exécuté directement sur l'appareil).
/// Couvre l'ensemble des 73 transporteurs du catalogue Kargo via :
/// 1) 18 connecteurs publics directs sur l'appareil (Cainiao 15 transporteurs, Chronopost/Shop2Shop, Mondial Relay,
///    Relais Colis, Colis Privé, Vinted Go, DPD, GLS, InPost, bpost, PostNL, Evri, Correos, PostNord,
///    Swiss Post, Poste Italiane, Packeta, Österreichische Post),
/// 2) API officielle La Poste Okapi v2 (clé locale Trousseau),
/// 3) API universelle 17TRACK v2.2 couvrant les 73 transporteurs (clé locale Trousseau),
/// 4) Retour honnête et lien officiel 1-tap si le transporteur bloque l'accès mobile direct.
enum ModeSuiviLocal: Equatable {
    case directPublic
    case apiOfficielleOuDirect
    case cle17TrackOuOfficiel

    var libelleCourt: String {
        switch self {
        case .directPublic: return "Suivi direct local"
        case .apiOfficielleOuDirect: return "Direct + API La Poste"
        case .cle17TrackOuOfficiel: return "Via clé 17TRACK ou lien officiel"
        }
    }
}

actor DirectTrackingEngine {
    static let shared = DirectTrackingEngine()

    private static let cacheTTL: TimeInterval = 300
    private static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 19_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/19.0 Mobile/15E148 Safari/604.1"

    static let cainiaoFamilyIDs: Set<String> = [
        "cainiao", "yunexpress", "yanwen", "fourpx", "shein", "jtexpress",
        "sunyou", "cne", "chinapost", "singpost", "sfexpress", "wanb",
        "temu", "ubi", "hongkongpost",
    ]

    static let publicDirectCarrierIDs: Set<String> = cainiaoFamilyIDs.union([
        "bpost", "postnl", "inpost", "chronopost", "shop2shop",
        "colissimo", "laposte", "pickup", "gls", "dpd", "vintedgo",
        "mondialrelay", "relaiscolis", "colisprive", "evri",
        "correos", "postnord", "swisspost", "poste_italiane",
        "packeta", "austrian_post",
    ])

    static let laposteApiCarrierIDs: Set<String> = [
        "colissimo", "laposte", "pickup", "chronopost", "shop2shop",
    ]

    static func supporteSuiviDirectPublic(_ carrierId: String) -> Bool {
        publicDirectCarrierIDs.contains(carrierId.lowercased())
    }

    static func modeSuiviLocal(pour carrierId: String) -> ModeSuiviLocal {
        let cid = carrierId.lowercased()
        if laposteApiCarrierIDs.contains(cid) { return .apiOfficielleOuDirect }
        if publicDirectCarrierIDs.contains(cid) { return .directPublic }
        return .cle17TrackOuOfficiel
    }

    static func couvertureCatalogue() -> (total: Int, directsPublics: Int, apiOfficielle: Int, universel17Track: Int) {
        let ids = Transporteur.tous.map(\.id)
        let directs = ids.filter { publicDirectCarrierIDs.contains($0) }.count
        let apiLP = ids.filter { laposteApiCarrierIDs.contains($0) }.count
        let t17 = ids.filter { track17CarrierCodes[$0] != nil }.count
        return (ids.count, directs, apiLP, t17)
    }

    static let track17CarrierCodes: [String: Int] = [
        "laposte": 6051, "colissimo": 6051, "chronopost": 6021, "shop2shop": 6021, "pickup": 6051,
        "mondialrelay": 100024, "relaiscolis": 100060, "colisprive": 100072, "vintedgo": 100765,
        "cchezvous": 100297, "heppner": 100523, "geodis": 100111, "schenker": 100054,
        "amazon": 100143, "stuart": 100668, "urby": 100856,
        "dpd": 100007, "gls": 100005, "ups": 100002, "fedex": 100003,
        "dhl_express": 100001, "dhl_paket": 7041, "dhl_ecommerce": 7047,
        "bpost": 2061, "postnl": 14041, "usps": 21051, "royalmail": 11031,
        "parcelforce": 11032, "yodel": 100017, "canadapost": 3041, "purolator": 100010,
        "correos": 19061, "correos_express": 100105, "seur": 100051, "mrw": 100090, "nacex": 100142,
        "poste_italiane": 9041, "brt": 100026, "sda": 100027, "swisspost": 19081,
        "austrian_post": 1051, "ctt": 16041, "anpost": 9021, "postnord": 19091,
        "post_lu": 12071, "poczta_polska": 16031, "packeta": 100253, "tnt": 100004,
        "evri": 100018, "hermes_de": 100031, "inpost": 100043, "aramex": 100006,
        "auspost": 1151, "japanpost": 10041, "landmark": 100074, "asendia": 100057, "spring_gds": 100112,
        "cainiao": 190271, "yunexpress": 190008, "yanwen": 190012, "fourpx": 190094,
        "sunyou": 190072, "cne": 190106, "chinapost": 3011, "singpost": 19011,
        "hongkongpost": 8011, "koreapost": 11051, "sfexpress": 100012, "wanb": 190375, "ubi": 190122,
        "jtexpress": 100797, "shein": 190707, "temu": 191093,
    ]

    // --- Regex de classification FR/EN (miroir exact de serveur/server.py) ---

    private static let exceptionRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:exception|incident|échec(?:\s+de\s+livraison)?|echec(?:\s+de\s+livraison)?|livraison\s+report[eé]e|report[eé]e?|tentative\s+de\s+livraison|delivery\s+attempt|non[\s\-]+livr[eé]e?|pas[\s\-]+livr[eé]e?|non[\s\-]+distribu[eé]e?|pas[\s\-]+distribu[eé]e?|undelivered|not\s+delivered|unable\s+to\s+deliver|impossible\s+de\s+livrer|retour(?:n[eé]e?)?\s+(?:[àa]\s+l['’]exp[eé]diteur|envoyeur)|return(?:ed)?\s+to\s+sender|refus[eé]e?|refused|failed|failure|adresse\s+incompl[eè]te|adresse\s+erron[eé]e|insufficient\s+address|wrong\s+address|retenu|bloqu[eé]|held|customs\s+hold|on\s+hold|probl[eè]me|problem|delayed|retard|alert|lost|perdu|avarie|endommag[eé]|damaged|annul[eé]|cancel+ed|avis[eé]|absent)(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let pendingDeliveryRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:not\s+yet\s+delivered|pas\s+encore\s+livr[eé]e?s?|non\s+encore\s+livr[eé]e?s?|awaiting\s+delivery|pending\s+delivery|en\s+attente\s+de\s+livraison|to\s+be\s+delivered)(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let handoffRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:(?:delivered|handed\s+over|hand\s*over|transferred|turned\s+over|passed)\s+to\s+(?:the\s+)?(?:local|destination|last[\s\-]?mile|next|regional|national)?\s*(?:carrier|courier|airline|customs|sorting(?:\s+center|\s+centre|\s+facility)?|hub|warehouse|facility|post(?:al)?(?:\s+service|\s+office)?|distribution(?:\s+center|\s+centre)?|transit(?:\s+hub|\s+center)?|airport|linehaul|partner|agent|logistics|delivery\s+(?:company|partner|provider|service))|remis\s+(?:au|à\s+la|a\s+la|aux)\s+(?:transporteur(?:\s+local)?|compagnie(?:\s+a[eé]rienne)?|douanes?|centre\s+de\s+tri|plateforme|partenaire|prestataire)|transf[eé]r[eé]e?\s+(?:au|vers\s+le|vers\s+la)\s+(?:transporteur|partenaire|centre\s+de\s+tri|plateforme))(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let negatedDeliveredRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:non|pas|jamais|not|never|unable\s+to|impossible\s+de|[eé]chec\s+de)\s+(?:(?:encore|yet)\s+)?(?:livr[eé]e?s?|delivered|distribu[eé]e?)(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let deliveredRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:livr[eé]e?s?|delivered|successfully\s+delivered|delivered\s+to\s+recipient|remis\s+au\s+destinataire|remis\s+en\s+main\s+propre|remis\s+dans\s+la\s+bo[iî]te|distribu[eé]e?(?:\s+au\s+destinataire)?|sign[eé]\s+par|signed\s+by|picked\s+up\s+by\s+recipient|retir[eé]\s+par\s+le\s+destinataire|retir[eé]\s+au\s+(?:point\s+relais|relais|locker)|picked\s+up\s+at\s+(?:the\s+)?(?:parcel\s*shop|locker)|colis\s+retir[eé])(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let deliveredToPickupPointRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:available\s+(?:at|in)\s+(?:the\s+)?(?:parcel\s*shop|locker|pick[\s\-]*up\s+point|collection\s+point)|ready\s+for\s+(?:pick[\s\-]*up|collection)|available\s+for\s+(?:pick[\s\-]*up|collection)|awaiting\s+pick[\s\-]*up|arrived\s+at\s+(?:the\s+)?(?:pick[\s\-]*up|parcel\s*shop|locker)|delivered\s+to\s+(?:the\s+)?(?:parcel\s*shop|locker|parcel\s*locker|pick[\s\-]*up(?:\s+point|\s+location)?|relay|access\s+point|collection\s+point)|deposited\s+in\s+(?:the\s+)?(?:locker|parcel\s*shop)|livr[eé]e?\s+(?:en|au|à\s+la|a\s+la)\s+(?:point\s+relais|relais|consigne|locker|bureau\s+de\s+poste)|disponible\s+(?:en|au|dans\s+le|à\s+la|a\s+la)\s+(?:point\s+relais|relais|consigne|locker|bureau\s+de\s+poste)|mis[e]?\s+[àa]\s+disposition(?:\s+(?:au|en|dans\s+le|à\s+la|a\s+la))?\s*(?:point\s+relais|relais|consigne|locker|bureau\s+de\s+poste)|pr[eê]t[e]?\s+[àa]\s+[eê]tre\s+retir[eé]e?|[àa]\s+retirer(?:\s+au\s+(?:relais|point\s+relais|locker))?)(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let outForDeliveryRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:en\s+cours\s+de\s+livraison|mise\s+en\s+livraison|pr[eé]paration\s+de\s+livraison|en\s+livraison|out\s+for\s+delivery|with\s+courier|avec\s+le\s+livreur|dans\s+la\s+tourn[eé]e|courier\s+out\s+for\s+delivery)(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let preAdviceRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:donn[eé]es\s+re[cç]ues|informations?\s+re[cç]ues|electronic\s+information\s+received|order\s+data\s+transmitted|information\s+sent|annonce\s+d['’]exp[eé]dition|[eé]tiquette|label\s+created|enregistr[eé]|announced|pre[\s\-]*advice|command[eé]|pr[eê]t\s+pour\s+l['’]exp[eé]dition|waiting\s+for\s+pick[\s\-]*up|order\s+placed|created)(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let customsRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:douane|customs|import\s+clearance|d[eé]douanement|dedouanement|clearance)(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let inTransitRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:transit|acheminement|plateforme|hub|arriv[eé]e?|d[eé]part|depart|sorted|tri[eé]|export|linehaul|departed|arrived|en\s+route)(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let shippedRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:exp[eé]di[eé]e?|pris\s+en\s+charge|shipped|accepted|collected|dropped\s+off|picked\s+up|d[eé]pos[eé]|dispatched|hand\s*over)(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static func matches(_ rx: NSRegularExpression?, in text: String) -> Bool {
        guard let rx else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return rx.firstMatch(in: text, range: range) != nil
    }

    static func estTransfertTransporteur(_ text: String) -> Bool {
        matches(handoffRx, in: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func libelleSource(_ rawSource: String) -> String {
        switch rawSource.lowercased() {
        case "cainiao": return "Cainiao"
        case "bpost": return "bpost"
        case "postnl": return "PostNL"
        case "inpost": return "InPost"
        case "chronopost": return "Chronopost"
        case "gls": return "GLS"
        case "dpd": return "DPD"
        case "vintedgo": return "Vinted Go"
        case "mondialrelay": return "Mondial Relay"
        case "relaiscolis": return "Relais Colis"
        case "colisprive": return "Colis Privé"
        case "evri": return "Evri"
        case "correos": return "Correos"
        case "postnord": return "PostNord"
        case "swisspost": return "Swiss Post"
        case "poste_italiane": return "Poste Italiane"
        case "packeta": return "Packeta"
        case "austrian_post": return "Österreichische Post"
        case "laposte_api": return "La Poste"
        case "17track": return "17TRACK"
        case "official_link": return "Lien officiel"
        default: return rawSource.isEmpty ? "Transporteur" : rawSource
        }
    }

    // --- Extraction honnête des métadonnées livreur depuis les textes d'événements ---

    private static let stopsRemainingRx = try? NSRegularExpression(
        pattern: #"(?:(\d{1,3})\s*(?:arr[eê]ts?|stops?|livraisons?)\s*(?:avant\s+(?:vous|toi|chez\s+vous|votre\s+(?:adresse|livraison|colis|domicile))|restants?|away|to\s+go|before\s+(?:you|your\s+(?:delivery|address)))|(?:encore|plus\s+que|il\s+reste)\s+(\d{1,3})\s*(?:arr[eê]ts?|stops?|livraisons?))"#,
        options: [.caseInsensitive]
    )

    private static let deliveryWindowRx = try? NSRegularExpression(
        pattern: #"(?:entre\s+(\d{1,2}\s*[hH:]\s*\d{0,2})\s*(?:et|[-–—])\s*(\d{1,2}\s*[hH:]\s*\d{0,2})|cr[eé]neau\s*(?:horaire)?\s*[:\-]?\s*(\d{1,2}\s*[hH:]\s*\d{0,2}\s*[-–—àa]\s*\d{1,2}\s*[hH:]\s*\d{0,2})|(\d{1,2}[hH]\d{2}\s*[-–—]\s*\d{1,2}[hH]\d{2}))"#,
        options: [.caseInsensitive]
    )

    static func extraireInfosLivreurDepuisTexte(_ text: String) -> (creneau: String?, arrets: Int?) {
        let ns = NSRange(text.startIndex..<text.endIndex, in: text)
        var stops: Int?
        if let rx = stopsRemainingRx, let m = rx.firstMatch(in: text, range: ns) {
            for grp in [1, 2] where m.range(at: grp).location != NSNotFound {
                if let r = Range(m.range(at: grp), in: text), let n = Int(text[r]), (0...200).contains(n) {
                    stops = n
                    break
                }
            }
        }
        var window: String?
        if let rx = deliveryWindowRx, let m = rx.firstMatch(in: text, range: ns) {
            if m.range(at: 1).location != NSNotFound, m.range(at: 2).location != NSNotFound,
               let r1 = Range(m.range(at: 1), in: text), let r2 = Range(m.range(at: 2), in: text) {
                window = "\(text[r1])–\(text[r2])".replacingOccurrences(of: " ", with: "")
            } else if m.range(at: 3).location != NSNotFound, let r3 = Range(m.range(at: 3), in: text) {
                window = String(text[r3]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else if m.range(at: 4).location != NSNotFound, let r4 = Range(m.range(at: 4), in: text) {
                window = String(text[r4]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return (window, stops)
    }

    static func lienSuiviLivreurOfficiel(carrierId: String, numero: String) -> String? {
        let code = Transporteur.normaliser(numero)
        guard !code.isEmpty else { return nil }
        switch carrierId.lowercased() {
        case "chronopost", "shop2shop":
            return "https://www.chronopost.fr/tracking-no-cms/suivi-page?langue=fr&listeNumerosLT=\(code)"
        case "dpd":
            return "https://trace.dpd.fr/fr/trace/\(code)"
        case "gls":
            return "https://gls-group.com/FR/fr/suivi-colis?match=\(code)"
        case "colisprive":
            return "https://www.colisprive.com/moncolis/pages/detailColis.aspx?numColis=\(code)"
        case "ups":
            return "https://www.ups.com/track?loc=fr_FR&tracknum=\(code)"
        case "amazon":
            return "https://track.amazon.fr/tracking/\(code)"
        case "dhl_express":
            return "https://www.dhl.com/fr-fr/home/tracking.html?tracking-id=\(code)"
        case "fedex":
            return "https://www.fedex.com/fedextrack/?trknbr=\(code)"
        case "evri":
            return "https://www.evri.com/track/parcel/\(code)"
        default:
            return nil
        }
    }

    /// Lien officiel du portail preuve de livraison (POD) du transporteur, en secours lorsque la photo exige un code postal ou une connexion.
    static func lienPreuveOfficielle(carrierId: String, numero: String) -> String? {
        let code = Transporteur.normaliser(numero)
        guard !code.isEmpty else { return nil }
        switch carrierId.lowercased() {
        case "colissimo", "laposte", "pickup":
            return "https://www.laposte.fr/outils/suivre-vos-envois?code=\(code)"
        case "chronopost", "shop2shop":
            return "https://www.chronopost.fr/tracking-no-cms/suivi-page?langue=fr&listeNumerosLT=\(code)"
        case "dpd":
            return "https://trace.dpd.fr/fr/trace/\(code)"
        case "gls":
            return "https://gls-group.com/FR/fr/suivi-colis?match=\(code)"
        case "ups":
            return "https://www.ups.com/track?loc=fr_FR&tracknum=\(code)"
        case "fedex":
            return "https://www.fedex.com/fedextrack/?trknbr=\(code)"
        case "dhl_express", "dhl_paket", "dhl_ecommerce":
            return "https://www.dhl.com/fr-fr/home/tracking.html?tracking-id=\(code)"
        case "amazon":
            return "https://track.amazon.fr/tracking/\(code)"
        case "colisprive":
            return "https://www.colisprive.com/moncolis/pages/detailColis.aspx?numColis=\(code)"
        case "evri":
            return "https://www.evri.com/track/parcel/\(code)"
        case "mondialrelay":
            return "https://www.mondialrelay.fr/suivi-de-colis/?numeroExpedition=\(code)"
        case "postnl":
            return "https://jouw.postnl.nl/track-and-trace/\(code)-FR-"
        case "bpost":
            return "https://track.bpost.cloud/btr/web/#/search?itemCode=\(code)&lang=fr"
        case "royalmail":
            return "https://www.royalmail.com/track-your-item#/tracking-results/\(code)"
        case "usps":
            return "https://tools.usps.com/go/TrackConfirmAction?tLabels=\(code)"
        default:
            return Transporteur.trouver(carrierId).url(pour: code)?.absoluteString
        }
    }

    // --- Extraction & filtrage strict des photos de livraison transporteur (POD) ---

    private static let podBlockedSubstrings: [String] = [
        "logo", "favicon", "sprite", "icon", "avatar", "emoji", "smiley",
        "pixel", "spacer", "blank", "1x1", "beacon", "open-track", "clicktrack",
        "banner", "header", "footer", "masthead", "newsletter", "promo",
        "facebook", "instagram", "twitter", "linkedin", "youtube", "tiktok", "pinterest",
        "app-store", "appstore", "google-play", "playstore", "badge",
        "barcode", "qrcode", "qr-code", "qr_code", "doubleclick", "google-analytics",
        "trustpilot", "rating", "stars", "unsubscribe", "checkmark", "arrow"
    ]

    private static let podDirectImageExtensions: [String] = [
        ".jpg", ".jpeg", ".png", ".webp", ".heic", ".avif"
    ]

    private static let podPositiveURLTokens: [String] = [
        "pod", "epod", "proof", "preuve", "delivery-photo", "delivery_photo", "deliveryphoto",
        "photo", "picture", "safeplace", "safe-place", "safe_place", "doorstep", "drop-photo",
        "drop_photo", "delivery-image", "delivery_image", "parcel-photo", "parcel_photo",
        "colis-photo", "signature", "livraison", "delivered"
    ]

    /// Vérifie qu'une URL candidate est une URL HTTPS propre et non un logo, icône ou pixel espion.
    static func estURLPhotoLivraisonValide(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 12 && trimmed.count <= 2048 else { return false }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "https",
              let host = url.host?.lowercased(), host.contains(".") else {
            return false
        }
        let low = trimmed.lowercased()
        if low.hasSuffix(".svg") || low.hasSuffix(".ico") || low.hasSuffix(".gif") || low.contains(".svg?") || low.contains(".gif?") {
            return false
        }
        for blocked in podBlockedSubstrings {
            if low.contains(blocked) { return false }
        }
        return true
    }

    /// Indique si l'URL pointe très probablement directement vers un fichier image (et non une page HTML portail).
    static func estURLImageDirecte(_ raw: String) -> Bool {
        guard estURLPhotoLivraisonValide(raw), let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return false
        }
        let path = url.path.lowercased()
        if podDirectImageExtensions.contains(where: { path.hasSuffix($0) }) {
            return true
        }
        let low = raw.lowercased()
        if low.contains("format=jpg") || low.contains("format=jpeg") || low.contains("format=png") || low.contains("format=webp") {
            return true
        }
        let imageEndpoints = ["/image", "/images/", "/photo", "/photos/", "/pod-image", "/podimage", "/deliveryphoto", "/media/", "/getpod", "/pod/image"]
        if imageEndpoints.contains(where: { path.contains($0) }) && !path.hasSuffix(".html") && !path.hasSuffix(".aspx") && !path.hasSuffix(".php") {
            return true
        }
        return false
    }

    private static let podPhotoKeyTokens: [String] = [
        "pod", "epod", "proof", "photo", "image", "picture", "safeplace", "safe_place",
        "deliveryphoto", "delivery_photo", "deliveryimage", "delivery_image", "doorstep",
        "drop_photo", "dropphoto", "parcelphoto", "parcel_photo", "preuve"
    ]

    private static let podCaptionKeyTokens: [String] = [
        "safeplace", "safe_place", "deliverylocation", "delivery_location",
        "signedby", "signed_by", "podcaption", "pod_caption", "podnote", "pod_note",
        "dropofflocation", "dropoff_location", "leftat", "left_at"
    ]

    /// Parcourt récursivement une réponse JSON transporteur (ou 17TRACK) pour extraire une photo POD, un lien portail POD et une légende.
    static func extrairePreuvePhotoDepuisJSON(_ root: Any, source: String) -> (photoURL: String?, portalURL: String?, caption: String?) {
        var foundPhoto: String?
        var foundPortal: String?
        var foundCaption: String?
        var visited = 0

        func walk(_ node: Any, parentKey: String, depth: Int) {
            guard depth <= 10, visited < 600 else { return }
            visited += 1
            if let dict = node as? [String: Any] {
                for (k, v) in dict {
                    let kl = k.lowercased()
                    if let str = v as? String {
                        let s = str.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !s.isEmpty else { continue }
                        let keyHintsPOD = podPhotoKeyTokens.contains(where: { kl.contains($0) }) || podPhotoKeyTokens.contains(where: { parentKey.contains($0) })
                        if keyHintsPOD && s.lowercased().hasPrefix("https://") && estURLPhotoLivraisonValide(s) {
                            if estURLImageDirecte(s) {
                                if foundPhoto == nil { foundPhoto = s }
                            } else if foundPortal == nil {
                                foundPortal = s
                            }
                        } else if foundCaption == nil && podCaptionKeyTokens.contains(where: { kl.contains($0) }) && !s.lowercased().hasPrefix("http") && s.count >= 3 && s.count <= 140 {
                            foundCaption = s
                        }
                    } else {
                        walk(v, parentKey: kl, depth: depth + 1)
                    }
                    if foundPhoto != nil && foundPortal != nil && foundCaption != nil { return }
                }
            } else if let arr = node as? [Any] {
                for item in arr.prefix(40) {
                    walk(item, parentKey: parentKey, depth: depth + 1)
                    if foundPhoto != nil && foundPortal != nil && foundCaption != nil { return }
                }
            }
        }

        walk(root, parentKey: "", depth: 0)
        if foundPhoto != nil && foundCaption == nil {
            foundCaption = "Photo de livraison \(libelleSource(source))"
        }
        return (foundPhoto, foundPortal, foundCaption)
    }

    /// Extrait une photo POD ou un lien portail POD depuis une page HTML publique de suivi transporteur.
    static func extrairePreuvePhotoDepuisHTML(_ html: String) -> (photoURL: String?, portalURL: String?, caption: String?) {
        var photoURL: String?
        var portalURL: String?
        var caption: String?
        let fullRange = NSRange(html.startIndex..<html.endIndex, in: html)

        if let imgRx = try? NSRegularExpression(pattern: #"<img\b[^>]*>"#, options: [.caseInsensitive]),
           let srcRx = try? NSRegularExpression(pattern: #"(?:src|data-src|data-original)\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive]),
           let altRx = try? NSRegularExpression(pattern: #"alt\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive]) {
            for m in imgRx.matches(in: html, range: fullRange).prefix(60) {
                guard let r = Range(m.range, in: html) else { continue }
                let tag = String(html[r])
                let nsTag = NSRange(tag.startIndex..<tag.endIndex, in: tag)
                guard let sm = srcRx.firstMatch(in: tag, range: nsTag),
                      let sr = Range(sm.range(at: 1), in: tag) else { continue }
                let candidate = String(tag[sr]).replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
                let tagLow = tag.lowercased()
                let hasPodSignal = podPositiveURLTokens.contains(where: { tagLow.contains($0) })
                guard hasPodSignal, estURLPhotoLivraisonValide(candidate), estURLImageDirecte(candidate) else { continue }
                photoURL = candidate
                if let am = altRx.firstMatch(in: tag, range: nsTag), let ar = Range(am.range(at: 1), in: tag) {
                    let alt = String(tag[ar]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if alt.count >= 4 && alt.count <= 120 { caption = alt }
                }
                break
            }
        }

        if let aRx = try? NSRegularExpression(pattern: #"<a\b[^>]*href\s*=\s*["']([^"']+)["'][^>]*>(.*?)</a>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]) {
            for m in aRx.matches(in: html, range: fullRange).prefix(80) {
                guard let hr = Range(m.range(at: 1), in: html),
                      let tr = Range(m.range(at: 2), in: html) else { continue }
                let href = String(html[hr]).replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
                let text = String(html[tr]).lowercased()
                let hrefLow = href.lowercased()
                let hintsPod = ["pod", "epod", "proof", "preuve", "photo", "signature"].contains(where: { hrefLow.contains($0) || text.contains($0) })
                guard hintsPod, estURLPhotoLivraisonValide(href) else { continue }
                if photoURL == nil && estURLImageDirecte(href) {
                    photoURL = href
                } else if portalURL == nil {
                    portalURL = href
                }
                if photoURL != nil && portalURL != nil { break }
            }
        }

        return (photoURL, portalURL, caption)
    }

    static func classifyStatus(_ text: String) -> (status: StatutColis, progress: Double) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (.inTransit, 0.40) }
        if matches(pendingDeliveryRx, in: trimmed) { return (.inTransit, 0.55) }
        if matches(exceptionRx, in: trimmed) { return (.exception, 0.55) }
        if matches(handoffRx, in: trimmed) { return (.inTransit, 0.62) }
        if matches(deliveredToPickupPointRx, in: trimmed) { return (.readyForPickup, 0.95) }
        if matches(deliveredRx, in: trimmed) && !matches(negatedDeliveredRx, in: trimmed) {
            return (.delivered, 1.0)
        }
        if matches(outForDeliveryRx, in: trimmed) { return (.outForDelivery, 0.85) }
        if matches(preAdviceRx, in: trimmed) { return (.ordered, 0.14) }
        if matches(customsRx, in: trimmed) { return (.inTransit, 0.65) }
        if matches(inTransitRx, in: trimmed) { return (.inTransit, 0.50) }
        if matches(shippedRx, in: trimmed) { return (.shipped, 0.28) }
        return (.inTransit, 0.40)
    }

    private struct RawEvent {
        let date: String
        let title: String
        let description: String
        let location: String
        let status: StatutColis
    }

    private struct LivePayload {
        let events: [RawEvent]
        let status: StatutColis
        let progress: Double
        let eta: String?
        let source: String
        var driverLat: Double? = nil
        var driverLon: Double? = nil
        var driverStopsRemaining: Int? = nil
        var driverWindow: String? = nil
        var driverLiveURL: String? = nil
        var podPhotoURL: String? = nil
        var podPortalURL: String? = nil
        var podCaption: String? = nil
    }

    private struct CacheEntry {
        let timestamp: Date
        let response: ServerTrackResponse
    }

    private let session: URLSession
    private var cache: [String: CacheEntry] = [:]

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 9
        cfg.timeoutIntervalForResource = 18
        self.session = URLSession(configuration: cfg)
    }

    func track(rawNumber: String, carrierId: String?, force: Bool = false) async -> ServerTrackResponse {
        let num = Transporteur.normaliser(rawNumber)
        var carrier = (carrierId != nil && carrierId != "auto")
            ? Transporteur.trouver(carrierId)
            : Transporteur.detecter(num)
        var cid = carrier.id
        let cacheKey = "\(num)|\(cid)"

        if !force, let hit = cache[cacheKey], Date().timeIntervalSince(hit.timestamp) < Self.cacheTTL {
            return hit.response
        }

        let laposteKey = KeychainHelper.charger(compte: .laposteApiKey)
        let track17Key = KeychainHelper.charger(compte: .track17ApiKey)

        var live: LivePayload?

        if Self.cainiaoFamilyIDs.contains(cid) {
            live = await trackCainiao(num)
        } else if cid == "bpost" {
            live = await trackBpost(num)
        } else if cid == "postnl" {
            live = await trackPostNL(num)
        } else if cid == "inpost" {
            live = await trackInPost(num)
        } else if cid == "chronopost" || cid == "shop2shop" {
            if let key = laposteKey { live = await trackLaPosteAPI(num, apiKey: key) }
            if live == nil { live = await trackChronopostHTML(num) }
        } else if cid == "colissimo" || cid == "laposte" || cid == "pickup" {
            if let key = laposteKey { live = await trackLaPosteAPI(num, apiKey: key) }
            if live == nil { live = await trackCainiao(num) }
        } else if cid == "gls" {
            live = await trackGLS(num)
        } else if cid == "dpd" {
            live = await trackDPD(num)
        } else if cid == "vintedgo" {
            live = await trackVintedGo(num)
        } else if cid == "mondialrelay" {
            live = await trackMondialRelay(num)
        } else if cid == "relaiscolis" {
            live = await trackRelaisColis(num)
        } else if cid == "colisprive" {
            live = await trackColisPrive(num)
        } else if cid == "evri" {
            live = await trackEvri(num)
        } else if cid == "correos" {
            live = await trackCorreos(num)
        } else if cid == "postnord" {
            live = await trackPostNord(num)
        } else if cid == "swisspost" {
            live = await trackSwissPost(num)
        } else if cid == "poste_italiane" {
            live = await trackPosteItaliane(num)
        } else if cid == "packeta" {
            live = await trackPacketa(num)
        } else if cid == "austrian_post" {
            live = await trackAustrianPost(num)
        } else if cid != "other" {
            // Tentative cross-border Cainiao pour les transporteurs internationaux/européens
            // avant fallback 17TRACK ou lien officiel
            if ["asendia", "landmark", "spring_gds", "koreapost", "dhl_ecommerce", "royalmail", "usps"].contains(cid) {
                live = await trackCainiao(num)
            }
        }

        // Sonde multi-connecteurs si transporteur non identifié
        if live == nil && cid == "other" {
            let probes: [(String, () async -> LivePayload?)] = [
                ("cainiao", { await self.trackCainiao(num) }),
                ("laposte", {
                    guard let key = laposteKey else { return nil }
                    return await self.trackLaPosteAPI(num, apiKey: key)
                }),
                ("chronopost", { await self.trackChronopostHTML(num) }),
                ("mondialrelay", { await self.trackMondialRelay(num) }),
                ("colisprive", { await self.trackColisPrive(num) }),
                ("bpost", { await self.trackBpost(num) }),
                ("postnl", { await self.trackPostNL(num) }),
                ("inpost", { await self.trackInPost(num) }),
                ("gls", { await self.trackGLS(num) }),
                ("dpd", { await self.trackDPD(num) }),
                ("vintedgo", { await self.trackVintedGo(num) }),
                ("relaiscolis", { await self.trackRelaisColis(num) }),
                ("evri", { await self.trackEvri(num) }),
                ("correos", { await self.trackCorreos(num) }),
                ("postnord", { await self.trackPostNord(num) }),
                ("swisspost", { await self.trackSwissPost(num) }),
                ("poste_italiane", { await self.trackPosteItaliane(num) }),
                ("packeta", { await self.trackPacketa(num) }),
                ("austrian_post", { await self.trackAustrianPost(num) }),
            ]
            for (probeId, fn) in probes {
                if let found = await fn(), !found.events.isEmpty {
                    live = found
                    carrier = Transporteur.trouver(probeId)
                    cid = probeId
                    break
                }
            }
        }

        // Fallback universel 17TRACK v2.2 si l'utilisateur a renseigné sa clé dans le Trousseau
        if live == nil, let token = track17Key {
            live = await track17TrackAPI(num, carrierId: cid, token: token)
        }

        let url = carrier.url(pour: num)?.absoluteString
        let result: ServerTrackResponse

        if let live, !live.events.isEmpty {
            let enriched = await enrichEvents(live.events, source: Self.libelleSource(live.source))
                .sorted { TrackingClient.parseDate($0.date) > TrackingClient.parseDate($1.date) }
            let dernierBrut = live.events.max {
                TrackingClient.parseDate($0.date) < TrackingClient.parseDate($1.date)
            } ?? live.events[0]
            let statutDernierEvenement = dernierBrut.status
            let dernierEnrichi = enriched.first
            let currentLoc = dernierEnrichi?.location ?? dernierBrut.location
            let lat = dernierEnrichi?.lat
            let lon = dernierEnrichi?.lon
            let textInfos = Self.extraireInfosLivreurDepuisTexte(
                ([live.eta ?? ""] + live.events.prefix(3).map { "\($0.title) \($0.description)" }).joined(separator: " ")
            )
            let driverWindow = live.driverWindow ?? textInfos.creneau
            let driverStops = live.driverStopsRemaining ?? textInfos.arrets
            let driverLiveURL = live.driverLiveURL ?? (statutDernierEvenement == .outForDelivery ? Self.lienSuiviLivreurOfficiel(carrierId: cid, numero: num) : nil)
            let podPortal = live.podPortalURL ?? (statutDernierEvenement == .delivered ? Self.lienPreuveOfficielle(carrierId: cid, numero: num) : nil)
            result = ServerTrackResponse(
                tracking_number: num,
                carrier: cid,
                carrier_name: carrier.nom,
                status: statutDernierEvenement.rawValue,
                progress: statutDernierEvenement.progressionDefaut,
                eta: live.eta,
                current_location: currentLoc,
                latitude: lat,
                longitude: lon,
                events: enriched,
                tracking_url: url,
                source: live.source,
                live: true,
                note: nil,
                driver_lat: live.driverLat,
                driver_lon: live.driverLon,
                driver_stops_remaining: driverStops,
                driver_window: driverWindow,
                driver_live_url: driverLiveURL,
                pod_photo_url: live.podPhotoURL,
                pod_portal_url: podPortal,
                pod_caption: live.podCaption
            )
        } else {
            let conseilCle: String
            if Self.laposteApiCarrierIDs.contains(cid), laposteKey == nil {
                conseilCle = "Accès mobile direct bloqué ou sans événement pour \(carrier.nom). Ajoute ta clé gratuite La Poste Okapi ou 17TRACK dans Réglages › Clés API, ou ouvre le suivi officiel."
            } else if Self.publicDirectCarrierIDs.contains(cid), track17Key == nil {
                conseilCle = "\(carrier.nom) n'a renvoyé aucun événement public (colis récent ou protection anti-bot). Ouvre le suivi officiel ou ajoute une clé 17TRACK dans Réglages › Clés API."
            } else if track17Key == nil {
                conseilCle = "\(carrier.nom) exige une authentification API — ajoute ta clé 17TRACK dans Réglages › Clés API pour le suivi automatique sur l'appareil, ou ouvre le suivi officiel."
            } else {
                conseilCle = "Aucun événement retourné pour le moment par \(carrier.nom) (vérifie le numéro ou réessaie plus tard)."
            }
            result = ServerTrackResponse(
                tracking_number: num,
                carrier: cid,
                carrier_name: carrier.nom,
                status: StatutColis.inTransit.rawValue,
                progress: 0.35,
                eta: nil,
                current_location: "",
                latitude: nil,
                longitude: nil,
                events: [],
                tracking_url: url,
                source: "official_link",
                live: false,
                note: conseilCle,
                driver_live_url: Self.lienSuiviLivreurOfficiel(carrierId: cid, numero: num)
            )
        }

        cache[cacheKey] = CacheEntry(timestamp: Date(), response: result)
        if cache.count > 250 {
            if let oldest = cache.min(by: { $0.value.timestamp < $1.value.timestamp })?.key {
                cache.removeValue(forKey: oldest)
            }
        }
        return result
    }

    private func enrichEvents(_ raw: [RawEvent], source: String) async -> [ServerEvent] {
        var out: [ServerEvent] = []
        var networkGeocodes = 0
        for ev in raw {
            let loc = ev.location.trimmingCharacters(in: .whitespacesAndNewlines)
            var lat: Double?
            var lon: Double?
            if !loc.isEmpty {
                if let hub = LocalGeocoder.matchKnownHub(LocalGeocoder.cleanPlace(loc)) {
                    lat = hub.lat
                    lon = hub.lon
                } else if networkGeocodes < 5 {
                    networkGeocodes += 1
                    if let coords = await LocalGeocoder.shared.geocode(loc, exact: false) {
                        lat = coords.lat
                        lon = coords.lon
                    }
                }
            }
            out.append(ServerEvent(
                date: ev.date,
                title: String(ev.title.prefix(120)),
                description: String(ev.description.prefix(240)),
                location: String(loc.prefix(80)),
                status: ev.status.rawValue,
                lat: lat,
                lon: lon,
                source: source,
                is_handoff: Self.estTransfertTransporteur(ev.description) || Self.estTransfertTransporteur(ev.title)
            ))
        }
        return out
    }

    // --- Utilitaires dates & encodage ---

    private func encodeQueryParam(_ raw: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#/?")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }

    private static func parisISO(dateStr: String, timeStr: String = "12:00:00") -> String {
        let parts = timeStr.split(separator: ":")
        let tClean = parts.count >= 3 ? timeStr : "\(timeStr):00"
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        df.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        if let date = df.date(from: "\(dateStr)T\(tClean)") {
            return ISO8601DateFormatter().string(from: date)
        }
        return ISO8601DateFormatter().string(from: Date())
    }

    private static func nowISO() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    // --- Connecteur 1 : Cainiao Global (15 transporteurs asiatiques / e-commerce) ---

    private func trackCainiao(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://global.cainiao.com/global/detail.json?mailNos=\(enc)&lang=fr-FR&language=fr-FR") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("https://global.cainiao.com/", forHTTPHeaderField: "Referer")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let modules = json["module"] as? [[String: Any]],
              let first = modules.first,
              let rawEvents = first["detailList"] as? [[String: Any]],
              !rawEvents.isEmpty else {
            return nil
        }

        let destCountry = (first["destCountry"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let origCountry = (first["originCountry"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let importIdx = rawEvents.firstIndex { item in
            let s = ((item["standerdDesc"] as? String) ?? "") + " " + ((item["desc"] as? String) ?? "")
            return s.lowercased().contains("import")
        }

        let bracketRx = try? NSRegularExpression(pattern: #"\[([^\]]{2,40})\]"#)
        var events: [RawEvent] = []
        for (idx, item) in rawEvents.prefix(25).enumerated() {
            let std = (item["standerdDesc"] as? String) ?? ""
            var desc = std.isEmpty ? ((item["desc"] as? String) ?? "") : std
            guard !desc.isEmpty else { continue }
            var loc = ""
            if let rx = bracketRx {
                let nsRange = NSRange(desc.startIndex..<desc.endIndex, in: desc)
                if let match = rx.firstMatch(in: desc, range: nsRange),
                   let rFull = Range(match.range, in: desc),
                   let rInner = Range(match.range(at: 1), in: desc) {
                    loc = String(desc[rInner]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let stripped = (desc[..<rFull.lowerBound] + desc[rFull.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !stripped.isEmpty { desc = stripped }
                    let country = (importIdx != nil && idx < importIdx!) ? destCountry : origCountry
                    if !country.isEmpty && !loc.lowercased().contains(country.lowercased()) {
                        loc = "\(loc.capitalized), \(country)"
                    }
                }
            }
            if loc.isEmpty, let city = item["city"] as? String {
                loc = city.trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let iso: String
            if let ts = item["time"] as? Double, ts > 0 {
                let secs = ts > 1e11 ? ts / 1000.0 : ts
                iso = secs > 1e9 ? ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: secs)) : Self.nowISO()
            } else if let tsInt = item["time"] as? Int, tsInt > 0 {
                let secs = Double(tsInt) > 1e11 ? Double(tsInt) / 1000.0 : Double(tsInt)
                iso = secs > 1e9 ? ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: secs)) : Self.nowISO()
            } else if let timeStr = item["timeStr"] as? String, !timeStr.isEmpty {
                iso = timeStr
            } else {
                iso = Self.nowISO()
            }

            let (st, _) = Self.classifyStatus(desc)
            events.append(RawEvent(date: iso, title: String(desc.prefix(90)), description: desc, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let topText = (first["statusDesc"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? events[0].title
        let (topStatus, progress) = Self.classifyStatus(topText)
        let pod = Self.extrairePreuvePhotoDepuisJSON(first, source: "cainiao")
        return LivePayload(events: events, status: topStatus, progress: progress, eta: nil, source: "cainiao", podPhotoURL: pod.photoURL, podPortalURL: pod.portalURL, podCaption: pod.caption)
    }

    // --- Connecteur 2 : bpost ---

    private func trackBpost(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://track.bpost.cloud/track/items?itemIdentifier=\(enc)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("https://track.bpost.cloud", forHTTPHeaderField: "Origin")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]],
              let item = items.first,
              let rawEvents = item["events"] as? [[String: Any]],
              !rawEvents.isEmpty else {
            return nil
        }

        var events: [RawEvent] = []
        for ev in rawEvents.prefix(25) {
            let key = ev["key"] as? [String: Any]
            let label = ((key?["fr"] as? String)
                ?? (key?["en"] as? String)
                ?? (key?["nl"] as? String)
                ?? (ev["description"] as? String)
                ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let loc = ((ev["location"] as? [String: Any])?["locationName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let d = (ev["date"] as? String) ?? ""
            let t = (ev["hour"] as? String) ?? "00:00:00"
            let iso = d.isEmpty ? Self.nowISO() : Self.parisISO(dateStr: d, timeStr: t)
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let dw = item["deliveryWindow"] as? [String: Any]
        let eta = dw?["startDate"] as? String
        let windowStr: String? = {
            if let s = dw?["startTime"] as? String, let e = dw?["endTime"] as? String, !s.isEmpty, !e.isEmpty {
                return "\(s.prefix(5))–\(e.prefix(5))"
            }
            return nil
        }()
        let pod = Self.extrairePreuvePhotoDepuisJSON(item, source: "bpost")
        return LivePayload(events: events, status: topStatus, progress: progress, eta: eta, source: "bpost", driverWindow: windowStr, podPhotoURL: pod.photoURL, podPortalURL: pod.portalURL, podCaption: pod.caption)
    }

    // --- Connecteur 3 : PostNL ---

    private func trackPostNL(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://jouw.postnl.nl/track-and-trace/api/trackAndTrace/\(enc)-FR-?language=fr") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("https://jouw.postnl.nl/", forHTTPHeaderField: "Referer")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let colli = json["colli"] as? [String: Any],
              let first = colli.values.first as? [String: Any] else {
            return nil
        }

        let observations = (first["observations"] as? [[String: Any]]) ?? (first["history"] as? [[String: Any]]) ?? []
        guard !observations.isEmpty else { return nil }
        var events: [RawEvent] = []
        for ev in observations.prefix(25) {
            let label = ((ev["description"] as? String) ?? (ev["statusDescription"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let loc = ((ev["location"] as? String) ?? (ev["city"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let iso = (ev["dateTime"] as? String) ?? (ev["date"] as? String) ?? Self.nowISO()
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let etaObj = first["eta"] as? [String: Any]
        let eta = etaObj?["start"] as? String
        let windowStr: String? = {
            if let s = etaObj?["start"] as? String, let e = etaObj?["end"] as? String,
               s.count >= 16, e.count >= 16 {
                let t1 = s[s.index(s.startIndex, offsetBy: 11)..<s.index(s.startIndex, offsetBy: 16)]
                let t2 = e[e.index(e.startIndex, offsetBy: 11)..<e.index(e.startIndex, offsetBy: 16)]
                return "\(t1)–\(t2)"
            }
            return nil
        }()
        let pod = Self.extrairePreuvePhotoDepuisJSON(first, source: "postnl")
        return LivePayload(events: events, status: topStatus, progress: progress, eta: eta, source: "postnl", driverWindow: windowStr, podPhotoURL: pod.photoURL, podPortalURL: pod.portalURL, podCaption: pod.caption)
    }

    // --- Connecteur 4 : InPost ---

    private func trackInPost(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://api-shipx-pl.easypack24.net/v1/tracking/\(enc)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let details = json["tracking_details"] as? [[String: Any]],
              !details.isEmpty else {
            return nil
        }

        var events: [RawEvent] = []
        for ev in details.prefix(25) {
            let raw = ((ev["status"] as? String) ?? "").replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { continue }
            let loc = ((ev["agency"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let iso = (ev["datetime"] as? String) ?? Self.nowISO()
            let (st, _) = Self.classifyStatus(raw)
            let title = raw.prefix(1).uppercased() + raw.dropFirst()
            events.append(RawEvent(date: iso, title: String(title.prefix(90)), description: raw, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let topText = ((json["status"] as? String) ?? events[0].title).replacingOccurrences(of: "_", with: " ")
        let (topStatus, progress) = Self.classifyStatus(topText)
        let pod = Self.extrairePreuvePhotoDepuisJSON(json, source: "inpost")
        return LivePayload(events: events, status: topStatus, progress: progress, eta: nil, source: "inpost", podPhotoURL: pod.photoURL, podPortalURL: pod.portalURL, podCaption: pod.caption)
    }

    // --- Connecteur 5 : Chronopost HTML ---

    private func trackChronopostHTML(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://www.chronopost.fr/tracking-no-cms/suivi-page?langue=fr&listeNumerosLT=\(enc)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let trRx = try? NSRegularExpression(pattern: #"<tr[^>]*>(.*?)</tr>"#, options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let tdRx = try? NSRegularExpression(pattern: #"<td[^>]*>(.*?)</td>"#, options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let tagRx = try? NSRegularExpression(pattern: #"<[^>]+>"#, options: []),
              let dtRx = try? NSRegularExpression(pattern: #"(\d{2})/(\d{2})/(\d{4})(?:\s+(\d{2}):(\d{2}))?"#, options: []) else {
            return nil
        }

        let fullRange = NSRange(html.startIndex..<html.endIndex, in: html)
        var events: [RawEvent] = []
        for trMatch in trRx.matches(in: html, range: fullRange) {
            guard let trRange = Range(trMatch.range(at: 1), in: html) else { continue }
            let row = String(html[trRange])
            let rowNS = NSRange(row.startIndex..<row.endIndex, in: row)
            let cells: [String] = tdRx.matches(in: row, range: rowNS).compactMap { tdMatch in
                guard let tdRange = Range(tdMatch.range(at: 1), in: row) else { return nil }
                let rawCell = String(row[tdRange])
                let stripped = tagRx.stringByReplacingMatches(in: rawCell, range: NSRange(rawCell.startIndex..<rawCell.endIndex, in: rawCell), withTemplate: " ")
                return stripped.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
            }
            guard cells.count >= 2 else { continue }
            let dateCell = cells[0]
            let dtNS = NSRange(dateCell.startIndex..<dateCell.endIndex, in: dateCell)
            guard let mDt = dtRx.firstMatch(in: dateCell, range: dtNS),
                  let rD = Range(mDt.range(at: 1), in: dateCell),
                  let rM = Range(mDt.range(at: 2), in: dateCell),
                  let rY = Range(mDt.range(at: 3), in: dateCell) else {
                continue
            }
            let hh = Range(mDt.range(at: 4), in: dateCell).map { String(dateCell[$0]) } ?? "12"
            let mi = Range(mDt.range(at: 5), in: dateCell).map { String(dateCell[$0]) } ?? "00"
            let iso = Self.parisISO(dateStr: "\(dateCell[rY])-\(dateCell[rM])-\(dateCell[rD])", timeStr: "\(hh):\(mi):00")
            let loc = cells.count >= 3 ? cells[1] : ""
            let label = cells.count >= 3 ? cells[2] : cells[1]
            guard !label.isEmpty else { continue }
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: String(loc.prefix(80)), status: st))
            if events.count >= 25 { break }
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let textWindow = Self.extraireInfosLivreurDepuisTexte(html)
        let pod = Self.extrairePreuvePhotoDepuisHTML(html)
        return LivePayload(
            events: events,
            status: topStatus,
            progress: progress,
            eta: nil,
            source: "chronopost",
            driverStopsRemaining: textWindow.arrets,
            driverWindow: textWindow.creneau,
            driverLiveURL: "https://www.chronopost.fr/tracking-no-cms/suivi-page?langue=fr&listeNumerosLT=\(enc)",
            podPhotoURL: pod.photoURL,
            podPortalURL: pod.portalURL,
            podCaption: pod.caption
        )
    }

    // --- Connecteur 6 : GLS ---

    private func trackGLS(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://gls-group.com/app/service/open/rest/FR/fr/rstt001?match=\(enc)&type=&caller=witt002") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tuStatus = json["tuStatus"] as? [[String: Any]],
              let first = tuStatus.first,
              let history = first["history"] as? [[String: Any]],
              !history.isEmpty else {
            return nil
        }

        var events: [RawEvent] = []
        for ev in history.prefix(25) {
            let label = ((ev["evtDscr"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let loc = ((ev["address"] as? [String: Any])?["city"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let d = (ev["date"] as? String) ?? ""
            let t = (ev["time"] as? String) ?? "12:00:00"
            let iso = d.isEmpty ? Self.nowISO() : Self.parisISO(dateStr: d, timeStr: t)
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let etaObj = first["arrivalTime"] as? [String: Any]
        let etaVal = (etaObj?["value"] as? String) ?? (first["deliveryDate"] as? String)
        let timeFrame = (first["deliveryTimeFrame"] as? [String: Any])
        let windowStr: String? = {
            if let f = timeFrame?["from"] as? String, let t = timeFrame?["to"] as? String, !f.isEmpty, !t.isEmpty {
                return "\(f)–\(t)"
            }
            return nil
        }()
        let pod = Self.extrairePreuvePhotoDepuisJSON(first, source: "gls")
        return LivePayload(
            events: events,
            status: topStatus,
            progress: progress,
            eta: etaVal,
            source: "gls",
            driverWindow: windowStr,
            driverLiveURL: "https://gls-group.com/FR/fr/suivi-colis?match=\(enc)",
            podPhotoURL: pod.photoURL,
            podPortalURL: pod.portalURL,
            podCaption: pod.caption
        )
    }

    // --- Connecteur 7 : DPD ---

    private func trackDPD(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://tracking.dpd.de/rest/plc/fr_FR/\(enc)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let parcellife = json["parcellife"] as? [String: Any],
              let scanInfo = parcellife["scanInfo"] as? [String: Any],
              let scans = scanInfo["scan"] as? [[String: Any]],
              !scans.isEmpty else {
            return nil
        }

        var events: [RawEvent] = []
        for ev in scans.suffix(25).reversed() {
            let content = (ev["scanDescription"] as? [String: Any])?["content"] as? [String] ?? []
            let desc = content.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !desc.isEmpty else { continue }
            let loc = ((ev["scanData"] as? [String: Any])?["location"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let iso = (ev["date"] as? String) ?? Self.nowISO()
            let (st, _) = Self.classifyStatus(desc)
            events.append(RawEvent(date: iso, title: String(desc.prefix(90)), description: desc, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let statusInfo = parcellife["statusInfo"] as? [[String: Any]] ?? []
        let activeInfo = statusInfo.first(where: { ($0["isCurrentStatus"] as? Bool) == true })
        let predict = parcellife["predict"] as? [String: Any]
        let driverWindow: String? = {
            if let tf = predict?["timeFrame"] as? String, !tf.isEmpty { return tf }
            if let s = predict?["startTime"] as? String, let e = predict?["endTime"] as? String, !s.isEmpty, !e.isEmpty {
                return "\(s)–\(e)"
            }
            return (activeInfo?["date"] as? String)
        }()
        let driverStops = (predict?["remainingStops"] as? Int) ?? (predict?["stops"] as? Int)
        let tourPos = (predict?["driverPosition"] as? [String: Any]) ?? (parcellife["driverPosition"] as? [String: Any])
        let driverLat = tourPos?["latitude"] as? Double ?? tourPos?["lat"] as? Double
        let driverLon = tourPos?["longitude"] as? Double ?? tourPos?["lon"] as? Double
        let pod = Self.extrairePreuvePhotoDepuisJSON(parcellife, source: "dpd")
        return LivePayload(
            events: events,
            status: topStatus,
            progress: progress,
            eta: predict?["date"] as? String,
            source: "dpd",
            driverLat: driverLat,
            driverLon: driverLon,
            driverStopsRemaining: driverStops,
            driverWindow: driverWindow,
            driverLiveURL: "https://trace.dpd.fr/fr/trace/\(enc)",
            podPhotoURL: pod.photoURL,
            podPortalURL: pod.portalURL,
            podCaption: pod.caption
        )
    }

    // --- Connecteur 8 : Vinted Go (__NEXT_DATA__) ---

    private func trackVintedGo(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://vintedgo.com/fr/tracking/\(enc)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let html = String(data: data, encoding: .utf8),
              let rx = try? NSRegularExpression(pattern: #"<script id="__NEXT_DATA__"[^>]*>(.*?)</script>"#, options: [.dotMatchesLineSeparators]),
              let match = rx.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
              let range = Range(match.range(at: 1), in: html),
              let jsonData = String(html[range]).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any] else {
            return nil
        }

        let rawEvents = (pageProps["events"] as? [[String: Any]])
            ?? ((pageProps["tracking"] as? [String: Any])?["events"] as? [[String: Any]])
            ?? []
        guard !rawEvents.isEmpty else { return nil }

        var events: [RawEvent] = []
        for ev in rawEvents.prefix(25) {
            let label = ((ev["description"] as? String) ?? (ev["title"] as? String) ?? (ev["label"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let loc = ((ev["location"] as? String) ?? (ev["city"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let iso = (ev["date"] as? String) ?? (ev["timestamp"] as? String) ?? Self.nowISO()
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let pod = Self.extrairePreuvePhotoDepuisJSON(pageProps, source: "vintedgo")
        return LivePayload(events: events, status: topStatus, progress: progress, eta: nil, source: "vintedgo", podPhotoURL: pod.photoURL, podPortalURL: pod.portalURL, podCaption: pod.caption)
    }

    // --- Connecteur 9 : API Officielle La Poste Okapi v2 (clé locale Trousseau) ---

    private func trackLaPosteAPI(_ num: String, apiKey: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://api.laposte.fr/suivi/v2/idships/\(enc)?lang=fr_FR") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(apiKey, forHTTPHeaderField: "X-Okapi-Key")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let shipment = json["shipment"] as? [String: Any],
              let rawEvents = shipment["event"] as? [[String: Any]],
              !rawEvents.isEmpty else {
            return nil
        }

        var events: [RawEvent] = []
        for ev in rawEvents.prefix(25) {
            let label = ((ev["label"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let loc = ((ev["site"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let iso = (ev["date"] as? String) ?? Self.nowISO()
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let pod = Self.extrairePreuvePhotoDepuisJSON(shipment, source: "laposte_api")
        return LivePayload(
            events: events,
            status: topStatus,
            progress: progress,
            eta: shipment["deliveryDate"] as? String,
            source: "laposte_api",
            podPhotoURL: pod.photoURL,
            podPortalURL: pod.portalURL,
            podCaption: pod.caption
        )
    }

    // --- Connecteur 10 : API 17TRACK v2.2 (clé locale Trousseau) ---

    private func track17TrackAPI(_ num: String, carrierId: String, token: String) async -> LivePayload? {
        var entry: [String: Any] = ["number": num]
        if let code = Self.track17CarrierCodes[carrierId] {
            entry["carrier"] = code
        }

        func postJSON(_ urlString: String) async -> [String: Any]? {
            guard let url = URL(string: urlString),
                  let body = try? JSONSerialization.data(withJSONObject: [entry]) else { return nil }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(token, forHTTPHeaderField: "17token")
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            req.httpBody = body
            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            return obj
        }

        var payload = await postJSON("https://api.17track.net/track/v2.2/gettrackinfo")
        var accepted = ((payload?["data"] as? [String: Any])?["accepted"] as? [[String: Any]]) ?? []
        if accepted.isEmpty {
            _ = await postJSON("https://api.17track.net/track/v2.2/register")
            try? await Task.sleep(for: .milliseconds(800))
            payload = await postJSON("https://api.17track.net/track/v2.2/gettrackinfo")
            accepted = ((payload?["data"] as? [String: Any])?["accepted"] as? [[String: Any]]) ?? []
        }
        guard let item = accepted.first,
              let trackInfo = item["track_info"] as? [String: Any] else {
            return nil
        }

        let providers = ((trackInfo["tracking"] as? [String: Any])?["providers"] as? [[String: Any]]) ?? []
        var rawEvents: [[String: Any]] = []
        for prov in providers {
            if let evs = prov["events"] as? [[String: Any]], !evs.isEmpty {
                rawEvents = evs
                break
            }
        }
        if rawEvents.isEmpty, let latest = trackInfo["latest_event"] as? [String: Any], latest["description"] != nil {
            rawEvents = [latest]
        }
        guard !rawEvents.isEmpty else { return nil }

        var events: [RawEvent] = []
        for ev in rawEvents.prefix(25) {
            let desc = ((ev["description"] as? String) ?? (ev["stage"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !desc.isEmpty else { continue }
            var loc = ((ev["location"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if loc.isEmpty, let addr = ev["address"] as? [String: Any] {
                loc = [addr["city"] as? String, addr["country"] as? String]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: ", ")
            }
            let iso = (ev["time_iso"] as? String) ?? (ev["time_utc"] as? String) ?? Self.nowISO()
            let (st, _) = Self.classifyStatus(desc)
            events.append(RawEvent(date: iso, title: String(desc.prefix(90)), description: desc, location: String(loc.prefix(80)), status: st))
        }
        guard !events.isEmpty else { return nil }

        let statusHint = ((trackInfo["latest_status"] as? [String: Any])?["status"] as? String) ?? ""
        let mapped: (StatutColis, Double)
        switch statusHint {
        case "Delivered": mapped = (.delivered, 1.0)
        case "OutForDelivery": mapped = (.outForDelivery, 0.85)
        case "AvailableForPickup": mapped = (.readyForPickup, 0.95)
        case "DeliveryFailure", "Exception": mapped = (.exception, 0.55)
        case "InTransit": mapped = (.inTransit, 0.55)
        case "InfoReceived": mapped = (.ordered, 0.14)
        default: mapped = Self.classifyStatus(events[0].title)
        }

        let est = (trackInfo["time_metrics"] as? [String: Any])?["estimated_delivery_date"] as? [String: Any]
        let eta = (est?["from"] as? String) ?? (est?["to"] as? String)
        let pod = Self.extrairePreuvePhotoDepuisJSON(trackInfo, source: "17track")
        return LivePayload(events: events, status: mapped.0, progress: mapped.1, eta: eta, source: "17track", podPhotoURL: pod.photoURL, podPortalURL: pod.portalURL, podCaption: pod.caption)
    }

    // --- Connecteur 11 : Mondial Relay (suivi public HTML/JSON) ---

    private func trackMondialRelay(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://www.mondialrelay.fr/suivi-de-colis/?numeroExpedition=\(enc)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        req.setValue("fr-FR,fr;q=0.9", forHTTPHeaderField: "Accept-Language")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }
        let parsed = parseGenericFrenchTrackingHTML(html, source: "mondialrelay")
        return parsed
    }

    // --- Connecteur 12 : Relais Colis (suivi public HTML) ---

    private func trackRelaisColis(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://www.relaiscolis.com/suivi-de-colis/?code=\(enc)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }
        return parseGenericFrenchTrackingHTML(html, source: "relaiscolis")
    }

    // --- Connecteur 13 : Colis Privé (API publique JSON + fallback HTML) ---

    private func trackColisPrive(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        if let apiURL = URL(string: "https://www.colisprive.com/moncolis/api/colis/\(enc)") {
            var req = URLRequest(url: apiURL)
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let hist = (json["historique"] as? [[String: Any]]) ?? (json["events"] as? [[String: Any]]),
               !hist.isEmpty {
                var events: [RawEvent] = []
                for ev in hist.prefix(25) {
                    let label = ((ev["libelle"] as? String) ?? (ev["description"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !label.isEmpty else { continue }
                    let loc = ((ev["lieu"] as? String) ?? (ev["ville"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let iso = (ev["date"] as? String) ?? Self.nowISO()
                    let (st, _) = Self.classifyStatus(label)
                    events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
                }
                if !events.isEmpty {
                    let (topStatus, progress) = Self.classifyStatus(events[0].title)
                    let pod = Self.extrairePreuvePhotoDepuisJSON(json, source: "colisprive")
                    return LivePayload(
                        events: events,
                        status: topStatus,
                        progress: progress,
                        eta: json["dateLivraisonPrevue"] as? String,
                        source: "colisprive",
                        driverWindow: json["creneauLivraison"] as? String,
                        driverLiveURL: "https://www.colisprive.com/moncolis/pages/detailColis.aspx?numColis=\(enc)",
                        podPhotoURL: pod.photoURL,
                        podPortalURL: pod.portalURL,
                        podCaption: pod.caption
                    )
                }
            }
        }
        guard let htmlURL = URL(string: "https://www.colisprive.com/moncolis/pages/detailColis.aspx?numColis=\(enc)") else { return nil }
        var hReq = URLRequest(url: htmlURL)
        hReq.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: hReq),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              var payload = parseGenericFrenchTrackingHTML(html, source: "colisprive") else {
            return nil
        }
        payload.driverLiveURL = "https://www.colisprive.com/moncolis/pages/detailColis.aspx?numColis=\(enc)"
        return payload
    }

    // --- Connecteur 14 : Evri / Hermes UK ---

    private func trackEvri(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://api.hermesworld.co.uk/enterprise-parcel-tracking-api/v1/parcels/\(enc)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawEvents = (json["trackingEvents"] as? [[String: Any]]) ?? (json["events"] as? [[String: Any]]),
              !rawEvents.isEmpty else {
            return nil
        }
        var events: [RawEvent] = []
        for ev in rawEvents.prefix(25) {
            let label = ((ev["trackingStage"] as? String) ?? (ev["description"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let loc = ((ev["location"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let iso = (ev["dateTime"] as? String) ?? (ev["date"] as? String) ?? Self.nowISO()
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let eta = (json["eta"] as? [String: Any])?["date"] as? String
        let pod = Self.extrairePreuvePhotoDepuisJSON(json, source: "evri")
        return LivePayload(
            events: events,
            status: topStatus,
            progress: progress,
            eta: eta,
            source: "evri",
            driverLiveURL: "https://www.evri.com/track/parcel/\(enc)",
            podPhotoURL: pod.photoURL,
            podPortalURL: pod.portalURL,
            podCaption: pod.caption
        )
    }

    // --- Connecteur 15 : Correos (Espagne) ---

    private func trackCorreos(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://api1.correos.es/digital-services/searchengines/api/v1/?text=\(enc)&language=EN&searchType=envio") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let shipments = json["shipment"] as? [[String: Any]],
              let first = shipments.first,
              let rawEvents = first["events"] as? [[String: Any]],
              !rawEvents.isEmpty else {
            return nil
        }
        var events: [RawEvent] = []
        for ev in rawEvents.prefix(25) {
            let label = ((ev["summaryText"] as? String) ?? (ev["extendedText"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let loc = ((ev["eventLocation"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let d = (ev["eventDate"] as? String) ?? ""
            let t = (ev["eventTime"] as? String) ?? "12:00:00"
            let iso = d.isEmpty ? Self.nowISO() : Self.parisISO(dateStr: d, timeStr: t)
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let pod = Self.extrairePreuvePhotoDepuisJSON(first, source: "correos")
        return LivePayload(events: events, status: topStatus, progress: progress, eta: nil, source: "correos", podPhotoURL: pod.photoURL, podPortalURL: pod.portalURL, podCaption: pod.caption)
    }

    // --- Connecteur 16 : PostNord (Nordics) ---

    private func trackPostNord(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://api2.postnord.com/rest/shipment/v5/trackandtrace/ntt/shipment/recipientview?id=\(enc)&locale=en") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let respObj = json["TrackingInformationResponse"] as? [String: Any],
              let shipments = respObj["shipments"] as? [[String: Any]],
              let first = shipments.first,
              let items = first["items"] as? [[String: Any]],
              let item = items.first,
              let rawEvents = item["events"] as? [[String: Any]],
              !rawEvents.isEmpty else {
            return nil
        }
        var events: [RawEvent] = []
        for ev in rawEvents.prefix(25).reversed() {
            let label = ((ev["eventDescription"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let loc = ((ev["location"] as? [String: Any])?["displayName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let iso = (ev["eventTime"] as? String) ?? Self.nowISO()
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let eta = item["estimatedTimeOfArrival"] as? String
        let pod = Self.extrairePreuvePhotoDepuisJSON(item, source: "postnord")
        return LivePayload(events: events, status: topStatus, progress: progress, eta: eta, source: "postnord", podPhotoURL: pod.photoURL, podPortalURL: pod.portalURL, podCaption: pod.caption)
    }

    // --- Connecteur 17 : Swiss Post ---

    private func trackSwissPost(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://service.post.ch/ekp-web/api/shipment/id/\(enc)/events/?lang=fr") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let rawEvents = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !rawEvents.isEmpty else {
            return nil
        }
        var events: [RawEvent] = []
        for ev in rawEvents.prefix(25) {
            let label = ((ev["text"] as? String) ?? (ev["description"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let loc = ((ev["city"] as? String) ?? (ev["location"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let iso = (ev["timestamp"] as? String) ?? (ev["date"] as? String) ?? Self.nowISO()
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let pod = Self.extrairePreuvePhotoDepuisJSON(rawEvents, source: "swisspost")
        return LivePayload(events: events, status: topStatus, progress: progress, eta: nil, source: "swisspost", podPhotoURL: pod.photoURL, podPortalURL: pod.portalURL, podCaption: pod.caption)
    }

    // --- Connecteur 18 : Poste Italiane ---

    private func trackPosteItaliane(_ num: String) async -> LivePayload? {
        guard let url = URL(string: "https://www.poste.it/online/dovequando/DQ-REST/ricercasemplice"),
              let body = try? JSONSerialization.data(withJSONObject: ["tipoRichiedente": "WEB", "codiceSpedizione": num, "periodoRicerca": 1]) else {
            return nil
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = body

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawEvents = json["listaMovimenti"] as? [[String: Any]],
              !rawEvents.isEmpty else {
            return nil
        }
        var events: [RawEvent] = []
        for ev in rawEvents.prefix(25).reversed() {
            let label = ((ev["statoLavorazione"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let loc = ((ev["luogo"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let iso: String
            if let ms = ev["dataOra"] as? Double, ms > 1e11 {
                iso = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: ms / 1000.0))
            } else {
                iso = Self.nowISO()
            }
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let pod = Self.extrairePreuvePhotoDepuisJSON(json, source: "poste_italiane")
        return LivePayload(events: events, status: topStatus, progress: progress, eta: nil, source: "poste_italiane", podPhotoURL: pod.photoURL, podPortalURL: pod.portalURL, podCaption: pod.caption)
    }

    // --- Connecteur 19 : Packeta / Zásilkovna ---

    private func trackPacketa(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://tracking.packeta.com/fr/?id=\(enc)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let html = String(data: data, encoding: .utf8) else {
            return nil
        }
        return parseGenericFrenchTrackingHTML(html, source: "packeta")
    }

    // --- Connecteur 20 : Österreichische Post ---

    private func trackAustrianPost(_ num: String) async -> LivePayload? {
        let enc = encodeQueryParam(num)
        guard let url = URL(string: "https://api.post.at/sendungsverfolgung/sendung/\(enc)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawEvents = (json["sendungsEvents"] as? [[String: Any]]) ?? (json["events"] as? [[String: Any]]),
              !rawEvents.isEmpty else {
            return nil
        }
        var events: [RawEvent] = []
        for ev in rawEvents.prefix(25) {
            let label = ((ev["text"] as? String) ?? (ev["reasontext"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { continue }
            let loc = ((ev["eventcity"] as? String) ?? (ev["eventpostalcode"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let iso = (ev["timestamp"] as? String) ?? Self.nowISO()
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: loc, status: st))
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let pod = Self.extrairePreuvePhotoDepuisJSON(json, source: "austrian_post")
        return LivePayload(events: events, status: topStatus, progress: progress, eta: nil, source: "austrian_post", podPhotoURL: pod.photoURL, podPortalURL: pod.portalURL, podCaption: pod.caption)
    }

    /// Extracteur HTML générique sûr pour pages publiques (Mondial Relay, Relais Colis, Colis Privé, Packeta).
    private func parseGenericFrenchTrackingHTML(_ html: String, source: String) -> LivePayload? {
        guard let trRx = try? NSRegularExpression(pattern: #"<(?:tr|li|div)[^>]*>(.*?)</(?:tr|li|div)>"#, options: [.dotMatchesLineSeparators, .caseInsensitive]),
              let tagRx = try? NSRegularExpression(pattern: #"<[^>]+>"#, options: []),
              let dtRx = try? NSRegularExpression(pattern: #"(\d{2})[/.\-](\d{2})[/.\-](\d{4})(?:\s*(?:à|a|-)?\s*(\d{2})[:hH](\d{2}))?"#, options: []) else {
            return nil
        }
        let fullRange = NSRange(html.startIndex..<html.endIndex, in: html)
        var events: [RawEvent] = []
        var seen: Set<String> = []
        for m in trRx.matches(in: html, range: fullRange) {
            guard let r = Range(m.range(at: 1), in: html) else { continue }
            let raw = String(html[r])
            guard raw.count < 1600 else { continue }
            let plain = tagRx.stringByReplacingMatches(in: raw, range: NSRange(raw.startIndex..<raw.endIndex, in: raw), withTemplate: " ")
                .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
            guard plain.count >= 16 && plain.count <= 260 else { continue }
            let nsPlain = NSRange(plain.startIndex..<plain.endIndex, in: plain)
            guard let mDt = dtRx.firstMatch(in: plain, range: nsPlain),
                  let rFull = Range(mDt.range, in: plain),
                  let rD = Range(mDt.range(at: 1), in: plain),
                  let rM = Range(mDt.range(at: 2), in: plain),
                  let rY = Range(mDt.range(at: 3), in: plain) else {
                continue
            }
            let hh = Range(mDt.range(at: 4), in: plain).map { String(plain[$0]) } ?? "12"
            let mi = Range(mDt.range(at: 5), in: plain).map { String(plain[$0]) } ?? "00"
            let iso = Self.parisISO(dateStr: "\(plain[rY])-\(plain[rM])-\(plain[rD])", timeStr: "\(hh):\(mi):00")
            let label = (plain[..<rFull.lowerBound] + " " + plain[rFull.upperBound...])
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-:|•")))
            guard label.count >= 8 else { continue }
            let key = "\(iso)|\(label.lowercased())"
            if seen.contains(key) { continue }
            seen.insert(key)
            let (st, _) = Self.classifyStatus(label)
            events.append(RawEvent(date: iso, title: String(label.prefix(90)), description: label, location: "", status: st))
            if events.count >= 20 { break }
        }
        guard !events.isEmpty else { return nil }
        let (topStatus, progress) = Self.classifyStatus(events[0].title)
        let infos = Self.extraireInfosLivreurDepuisTexte(events.prefix(3).map(\.description).joined(separator: " "))
        let pod = Self.extrairePreuvePhotoDepuisHTML(html)
        return LivePayload(
            events: events,
            status: topStatus,
            progress: progress,
            eta: nil,
            source: source,
            driverStopsRemaining: infos.arrets,
            driverWindow: infos.creneau,
            podPhotoURL: pod.photoURL,
            podPortalURL: pod.portalURL,
            podCaption: pod.caption
        )
    }
}
