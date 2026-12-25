import Foundation

/// Parseur local d'e-mails de livraison (portage Swift autonome de `serveur/gmail_sync.py`).
/// Extrait les numéros de suivi, transporteurs, marchands, codes de retrait, dates limites et adresses point relais,
/// à la fois pour l'API Gmail OAuth et pour le collage manuel d'un e-mail/SMS.
enum GmailEmailParser {

    struct PickupMetadata: Hashable {
        var pickupCode: String?
        var pickupDeadlineISO: String?
        var pickupLocation: String?
        var deliveryWindow: String?
        var stopsRemaining: Int?
    }

    struct DeliveryPhotoMetadata: Hashable {
        var photoURL: String?
        var portalURL: String?
        var caption: String?
    }

    private struct ExtractionRule {
        let regex: NSRegularExpression
        let forcedCarrier: String?
        let requiresContext: Bool
    }

    // MARK: - Marchands & exclusions

    private static let merchantDomains: [(pattern: NSRegularExpression, label: String)] = {
        let map: [(String, String)] = [
            ("amazon", "Amazon"), ("vinted", "Vinted"), ("aliexpress", "AliExpress"),
            ("shein", "Shein"), ("temu", "Temu"), ("apple", "Apple"),
            ("fnac", "Fnac"), ("darty", "Darty"), ("cdiscount", "Cdiscount"),
            ("boulanger", "Boulanger"), ("zara", "Zara"), ("hm.com", "H&M"), ("h&m", "H&M"),
            ("nike", "Nike"), ("adidas", "Adidas"), ("zalando", "Zalando"),
            ("asos", "ASOS"), ("sephora", "Sephora"), ("decathlon", "Decathlon"),
            ("leroymerlin", "Leroy Merlin"), ("leroy merlin", "Leroy Merlin"),
            ("ikea", "IKEA"), ("rakuten", "Rakuten"), ("ebay", "eBay"),
            ("leboncoin", "Leboncoin"), ("backmarket", "Back Market"), ("back market", "Back Market"),
            ("colissimo", "Colissimo"), ("laposte", "La Poste"), ("la poste", "La Poste"),
            ("chronopost", "Chronopost"), ("mondialrelay", "Mondial Relay"), ("mondial relay", "Mondial Relay"),
            ("relaiscolis", "Relais Colis"), ("relais colis", "Relais Colis"),
            ("colisprive", "Colis Privé"), ("colis prive", "Colis Privé"),
            ("dpd", "DPD"), ("gls", "GLS"), ("ups", "UPS"), ("fedex", "FedEx"), ("dhl", "DHL"),
            ("cainiao", "Cainiao"), ("vintedgo", "Vinted Go"), ("vinted go", "Vinted Go"),
            ("inpost", "InPost"), ("bpost", "bpost"), ("postnl", "PostNL"), ("evri", "Evri"),
            ("geodis", "Geodis"), ("schenker", "DB Schenker"), ("shop2shop", "Shop2Shop"),
            ("pickup", "Pickup"), ("cchezvous", "Vir / C Chez Vous"), ("c chez vous", "Vir / C Chez Vous"),
            ("heppner", "Heppner"), ("stuart", "Stuart"), ("urby", "Urby"),
            ("myhermes", "Hermes DE"), ("seur", "SEUR"), ("mrw", "MRW"),
            ("brt", "BRT (Bartolini)"), ("bartolini", "BRT (Bartolini)"),
            ("packeta", "Packeta"), ("zasilkovna", "Packeta"), ("postnord", "PostNord"),
            ("ctt", "CTT"), ("anpost", "An Post"), ("an post", "An Post"),
            ("parcelforce", "Parcelforce"), ("yodel", "Yodel"), ("aramex", "Aramex"),
            ("auspost", "Australia Post"), ("japanpost", "Japan Post"), ("purolator", "Purolator"),
            ("asendia", "Asendia"), ("landmarkglobal", "Landmark Global"), ("sunyou", "SunYou"),
            ("cne", "CNE Express"), ("chinapost", "China Post"), ("singpost", "Singapore Post"),
            ("sf-express", "SF Express"), ("sf-international", "SF Express"),
            ("wanbexpress", "Wanb Express"), ("gofo", "Temu / GOFO"), ("koreapost", "Korea Post"),
            ("hongkongpost", "Hong Kong Post"), ("correos", "Correos"), ("poste.it", "Poste Italiane"),
            ("post.ch", "Swiss Post"), ("canadapost", "Canada Post"), ("royalmail", "Royal Mail"),
            ("usps", "USPS"), ("tnt", "TNT"), ("yunexpress", "YunExpress"),
            ("yanwen", "Yanwen"), ("4px", "4PX"), ("jtexpress", "J&T Express"),
        ]
        return map.compactMap { key, label in
            let escaped = NSRegularExpression.escapedPattern(for: key)
            guard let rx = try? NSRegularExpression(pattern: "(?<!\\w)\(escaped)(?!\\w)", options: [.caseInsensitive]) else {
                return nil
            }
            return (rx, label)
        }
    }()

    private static let excludedDeliveryRx = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:uber\s*eats|uber|deliveroo|just\s*eat|glovo)(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let subjectShippingRx = try? NSRegularExpression(
        pattern: #"(colis|suivi|livraison|exp[eé]di[eé]|exp[eé]dition|envoy[eé]|en transit|en cours de livraison|livr[eé]|point relais|consigne|locker|retrait|code pin|tracking|shipped|shipment|dispatched|delivery|out for delivery|delivered|parcel|package|order shipped)"#,
        options: [.caseInsensitive]
    )

    // MARK: - Règles d'extraction numéros de suivi

    private static let extractionRules: [ExtractionRule] = {
        let specs: [(String, String?, Bool, NSRegularExpression.Options)] = [
            (#"\b(1Z[0-9A-Z]{16})\b"#, "ups", false, []),
            (#"\b(TBA\d{12}|TBC\d{12}|TBM\d{12})\b"#, "amazon", false, []),
            (#"\b(FR\d{11}[A-Z]{2})\b"#, "chronopost", false, []),
            (#"\b(YT\d{16}|YUN\d{14,18})\b"#, "yunexpress", false, []),
            (#"\b(LP\d{14,18}|CNFR\d{10,16})\b"#, "cainiao", false, []),
            (#"\b(4PX\d{12,18})\b"#, "fourpx", false, []),
            (#"\b(YW\d{12,18})\b"#, "yanwen", false, []),
            (#"\b(0034\d{16})\b"#, "dhl_paket", false, []),
            (#"\b(JJD\d{18}|JD\d{18})\b"#, "dhl_express", false, []),
            (#"\b((?:94|93|92|95)\d{18,20})\b"#, "usps", false, []),
            (#"\b(3S[A-Z0-9]{11,16})\b"#, "postnl", false, []),
            (#"\b(3232\d{18,22})\b"#, "bpost", false, []),
            (#"\b([6789][A-Z]\d{11})\b"#, "colissimo", false, []),
            (#"\b((?:XT|XR|XW|XS|XL|XA|XB|XC|XD|XE|XF|XG|XH|XI|XJ|XK|XM|XN|XO|XP|XQ|XY|XZ|ET|EX)\d{9}[A-Z]{2})\b"#, "chronopost", false, []),
            (#"\b([A-Z]{2}\d{9}(?:FR|GB|DE|ES|IT|NL|BE|CH|CA|US|CN|HK|SG|JP))\b"#, nil, false, []),
            (#"\b(H0[0-9A-Z]{14})\b"#, "evri", false, []),
            (#"\b(VG[0-9A-Z]{8,16}|VINT[0-9A-Z]{6,14})\b"#, "vintedgo", false, []),
            (#"\b(6\d{23}|IP\d{10,16})\b"#, "inpost", false, []),
            (#"\b(MR\d{8,10})\b"#, "mondialrelay", false, []),
            (#"\b(RC\d{8,12}|[A-Z]{1,2}\d{8,10}RC)\b"#, "relaiscolis", false, []),
            (#"\b([QC]\d{11}|5\d{16})\b"#, "colisprive", false, []),
            (#"\b(Z\d{7,10})\b"#, "gls", false, []),
            (#"\b(GE\d{9}WW)\b"#, "tnt", false, []),
            (#"\b(DT\d{12})\b"#, "fedex", false, []),
            (#"\b(JT\d{12,16})\b"#, "jtexpress", false, []),
            (#"\b(SH[A-Z]{0,2}\d{12,16})\b"#, "shein", false, []),
            (#"\b(S2S\d{9,14}|2S\d{11,13})\b"#, "shop2shop", false, []),
            (#"\b(SY[A-Z]{1,2}\d{9,12})\b"#, "sunyou", false, []),
            (#"\b(SF\d{12,15})\b"#, "sfexpress", false, []),
            (#"\b(WNBAA\d{10,14})\b"#, "wanb", false, []),
            (#"\b(3A5V\d{9,12}|CNE\d{10,16})\b"#, "cne", false, []),
            (#"\b(GM\d{16,20})\b"#, "dhl_ecommerce", false, []),
            (#"\b(GF\d{12,18})\b"#, "temu", false, []),
            (#"\b(LTN\d{8,12}N\d?)\b"#, "landmark", false, []),
            (#"\b(0\d{13})\b"#, "dpd", true, []),
            (#"\b(\d{14})\b"#, "dpd", true, []),
            (#"\b(\d{11})\b"#, "gls", true, []),
            (#"\b(\d{8})\b"#, "mondialrelay", true, []),
            (#"(?:n[°o]?\s*de\s*suivi|num[eé]ro\s*de\s*suivi|tracking\s*(?:number|code|id|#)|suivre\s*(?:mon|votre)\s*colis|num[eé]ro\s*de\s*colis|colis\s*n[°o]?|exp[eé]dition\s*n[°o]?)\s*[:#\-]?\s*([A-Z0-9]{8,26})"#, nil, false, [.caseInsensitive]),
        ]
        return specs.compactMap { pat, carrier, ctx, opts in
            guard let rx = try? NSRegularExpression(pattern: pat, options: opts) else { return nil }
            return ExtractionRule(regex: rx, forcedCarrier: carrier, requiresContext: ctx)
        }
    }()

    private static let urlTrackingParams: Set<String> = [
        "code", "tracking", "tracking-id", "trackingnumber", "tracking_number",
        "tracknum", "trknbr", "numeroexpedition", "listenumeroslt", "mailnolist",
        "mailnos", "match", "number", "ref", "refnumber", "itemcode", "piececode",
        "nums", "tlabels", "id", "parcelid", "numcolis", "cons",
    ]

    private static let knownTrackingHosts: [String] = [
        "laposte.fr", "chronopost.fr", "mondialrelay.fr", "relaiscolis.com",
        "colisprive.com", "dpd.fr", "dpd.de", "gls-group.", "ups.com",
        "fedex.com", "dhl.", "amazon.", "vintedgo.com", "cainiao.com",
        "yuntrack.com", "yw56.com.cn", "4px.com", "inpost.fr", "bpost.cloud",
        "postnl.nl", "evri.com", "17track.net", "tnt.com", "geodis.com",
        "dbschenker.com", "correos.es", "poste.it", "post.ch", "usps.com",
        "royalmail.com", "canadapost",
    ]

    private static let urlPathRx = try? NSRegularExpression(
        pattern: #"/(?:tracking|trace|parcel|suivi|detail|risultati-spedizioni|idships)/([A-Z0-9]{8,26})(?:[/?#]|$)"#,
        options: [.caseInsensitive]
    )

    private static let hrefRx = try? NSRegularExpression(
        pattern: #"href\s*=\s*["']([^"']+)["']"#,
        options: [.caseInsensitive]
    )

    private static let inlineUrlRx = try? NSRegularExpression(
        pattern: #"https?://[^\s<>'""]+"#,
        options: [.caseInsensitive]
    )

    private static let imgTagRx = try? NSRegularExpression(
        pattern: #"<img\b[^>]*>"#,
        options: [.caseInsensitive]
    )

    private static let imgSrcRx = try? NSRegularExpression(
        pattern: #"(?:src|data-src|data-original)\s*=\s*["']([^"']+)["']"#,
        options: [.caseInsensitive]
    )

    private static let imgAltRx = try? NSRegularExpression(
        pattern: #"alt\s*=\s*["']([^"']+)["']"#,
        options: [.caseInsensitive]
    )

    private static let imgWidthRx = try? NSRegularExpression(
        pattern: #"\bwidth\s*=\s*["']?(\d{1,4})"# ,
        options: [.caseInsensitive]
    )

    private static let imgHeightRx = try? NSRegularExpression(
        pattern: #"\bheight\s*=\s*["']?(\d{1,4})"# ,
        options: [.caseInsensitive]
    )

    private static let deliveryContextRx = try? NSRegularExpression(
        pattern: #"(livr[eé]|delivered|preuve|proof\s+of\s+delivery|photo\s+de\s+livraison|photo\s+du\s+livreur|delivery\s+photo|safe\s*place|front\s+door|bo[iî]te\s+aux\s+lettres|devant\s+la\s+porte|remis\s+[àa]|d[eé]pos[eé])"#,
        options: [.caseInsensitive]
    )

    // MARK: - Métadonnées point relais

    private static let pickupCodeRxs: [NSRegularExpression] = [
        try? NSRegularExpression(
            pattern: #"(?:code\s+(?:de\s+retrait|pin|d['’]ouverture|d['’]acc[eè]s|secret|casier|locker|de\s+r[eé]cup[eé]ration|pickup|pour\s+ouvrir|unique)|pin\s+de\s+retrait|pickup\s+code|opening\s+code|collection\s+code|mot\s+de\s+passe\s+de\s+retrait)(?:\s*(?:est|is|pour\s+ouvrir(?:\s+le\s+casier)?|[:#\-=>]))*\s*([A-Z0-9]{4,8})(?!\w)"#,
            options: [.caseInsensitive]
        ),
        try? NSRegularExpression(
            pattern: #"(?:(?:saisir|entrer|composer|taper)\s+le\s+code)\s*[:#\-]?\s*([0-9]{4,8})(?!\w)"#,
            options: [.caseInsensitive]
        ),
        try? NSRegularExpression(
            pattern: #"(?:\bpin\b\s*[:#\-]\s*)([0-9]{4,8})(?!\w)"#,
            options: [.caseInsensitive]
        ),
    ].compactMap { $0 }

    private static let pickupBadWords: Set<String> = [
        "CODE", "POUR", "VOTRE", "RETRAIT", "COLIS", "LOCKER", "CASIER",
        "POINTS", "RELAIS", "SUIVI", "HTTPS", "HTTP", "MAIL", "COMMANDE",
        "MERCI", "EMAIL", "CLIENT", "OUVRIR", "UNIQUE", "SECRET", "PICKUP",
        "VALID", "DISPO", "AVANT", "JOURS", "JOUR", "DATE", "LIEN", "CLICK",
    ]

    private static let frMonths: [String: Int] = [
        "janv": 1, "janvier": 1, "jan": 1, "january": 1,
        "fev": 2, "févr": 2, "fevr": 2, "février": 2, "fevrier": 2, "feb": 2, "february": 2,
        "mars": 3, "mar": 3, "march": 3,
        "avr": 4, "avril": 4, "apr": 4, "april": 4,
        "mai": 5, "may": 5,
        "juin": 6, "jun": 6, "june": 6,
        "juil": 7, "juillet": 7, "jul": 7, "july": 7,
        "aout": 8, "août": 8, "aug": 8, "august": 8,
        "sept": 9, "septembre": 9, "sep": 9, "september": 9,
        "oct": 10, "octobre": 10, "october": 10,
        "nov": 11, "novembre": 11, "november": 11,
        "dec": 12, "déc": 12, "décembre": 12, "decembre": 12, "december": 12,
    ]

    private static let deadlineNumRx = try? NSRegularExpression(
        pattern: #"(?:jusqu['’]au|avant\s+le|limite\s+(?:de\s+retrait\s*)?:?|recuperer\s+avant\s+le|r[eé]cup[eé]rer\s+avant\s+le|date\s+limite(?:\s+de\s+retrait)?\s*:?|retirer\s+avant\s+le|disponible\s+jusqu['’]au|pick\s*up\s+by|collect\s+by|held\s+until)\s*(?:(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)\s+)?(\d{1,2})[/.\-](\d{1,2})(?:[/.\-](\d{2,4}))?"#,
        options: [.caseInsensitive]
    )

    private static let deadlineWordRx = try? NSRegularExpression(
        pattern: #"(?:jusqu['’]au|avant\s+le|limite\s+(?:de\s+retrait\s*)?:?|r[eé]cup[eé]rer\s+avant\s+le|date\s+limite(?:\s+de\s+retrait)?\s*:?|retirer\s+avant\s+le|disponible\s+jusqu['’]au|pick\s*up\s+by|collect\s+by|held\s+until)\s*(?:(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)\s+)?(\d{1,2})\s+([a-zéûîôàèùA-ZÉÛÎÔÀÈÙ]{3,12})\.?(?:\s+(\d{4}))?"#,
        options: [.caseInsensitive]
    )

    private static let deadlineDaysRx = try? NSRegularExpression(
        pattern: #"(?:disponible(?:s)?\s+(?:pendant|durant)|conserv[eé]e?(?:s)?\s+(?:pendant|durant)|gard[eé]e?(?:s)?\s+(?:pendant|durant)?|sous|dans\s+les|available\s+for|held\s+for)\s+(\d{1,2})\s*(?:jours?\s*(?:ouvr[eé]s?|calendaires?)?|days?)"#,
        options: [.caseInsensitive]
    )

    private static let pickupLocationRxs: [NSRegularExpression] = [
        try? NSRegularExpression(
            pattern: #"(?:(?:point\s+relais|relais\s+pickup|amazon\s+locker|vinted\s+go\s+locker|locker\s+inpost|consigne|bureau\s+de\s+poste|disponible\s+chez|disponible\s+au\s+point|disponible\s+[àa]\s+la\s+consigne|adresse\s+de\s+retrait)\s*[:\-]\s*)([^\n\r|;•<]{4,95})"#,
            options: [.caseInsensitive]
        ),
        try? NSRegularExpression(
            pattern: #"(?:(?:au\s+point\s+relais|dans\s+votre\s+locker|au\s+locker|chez\s+votre\s+commer[cç]ant)\s+)([A-ZÀ-Ý0-9][^\n\r|;•<.,]{3,75})"#,
            options: []
        ),
    ].compactMap { $0 }

    // MARK: - API Publique

    static func estLivraisonExclue(sender: String, subject: String) -> Bool {
        let hay = "\(sender) \(subject)"
        guard let rx = excludedDeliveryRx else { return false }
        let range = NSRange(hay.startIndex..., in: hay)
        return rx.firstMatch(in: hay, range: range) != nil
    }

    static func estCandidatTransport(sender: String, subject: String) -> Bool {
        if estLivraisonExclue(sender: sender, subject: subject) { return false }
        if matchMerchantDomain("\(sender) \(subject)") != nil { return true }
        return matchesShippingWords(subject)
    }

    static func inferMerchant(sender: String, subject: String) -> String {
        if let matched = matchMerchantDomain("\(sender) \(subject)") {
            return matched
        }
        if let rx = try? NSRegularExpression(pattern: #"^\s*"?([^"<]+)"?\s*<"#),
           let m = rx.firstMatch(in: sender, range: NSRange(sender.startIndex..., in: sender)),
           let r = Range(m.range(at: 1), in: sender) {
            let name = String(sender[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            if name.count >= 2 && name.count <= 32 {
                return name
            }
        }
        return "Marchand"
    }

    static func inferCarrierFromContext(_ text: String) -> String? {
        let low = text.lowercased()
        let hints: [(String, String)] = [
            ("chronopost", "chronopost"), ("colissimo", "colissimo"), ("la poste", "laposte"),
            ("laposte", "laposte"), ("mondial relay", "mondialrelay"), ("mondialrelay", "mondialrelay"),
            ("relais colis", "relaiscolis"), ("colis privé", "colisprive"), ("colis prive", "colisprive"),
            ("vinted go", "vintedgo"), ("vintedgo", "vintedgo"), ("inpost", "inpost"),
            ("cainiao", "cainiao"), ("yunexpress", "yunexpress"), ("yanwen", "yanwen"),
            ("4px", "fourpx"), ("dpd", "dpd"), ("gls", "gls"), ("ups", "ups"),
            ("fedex", "fedex"), ("dhl express", "dhl_express"), ("dhl paket", "dhl_paket"),
            ("dhl", "dhl_express"), ("bpost", "bpost"), ("postnl", "postnl"),
            ("evri", "evri"), ("shop2shop", "shop2shop"), ("amazon", "amazon"),
            ("shein", "shein"), ("temu", "temu"), ("gofo", "temu"),
            ("usps", "usps"), ("royal mail", "royalmail"), ("tnt", "tnt"),
        ]
        for (needle, cid) in hints {
            if low.contains(needle) { return cid }
        }
        return nil
    }

    static func cleanHTMLPreservingLinks(_ rawHTML: String) -> (text: String, links: [String]) {
        var links: [String] = []
        if let hrefRx {
            let nsRange = NSRange(rawHTML.startIndex..., in: rawHTML)
            for m in hrefRx.matches(in: rawHTML, range: nsRange) {
                if let r = Range(m.range(at: 1), in: rawHTML) {
                    let href = unescapeHTML(String(rawHTML[r])).trimmingCharacters(in: .whitespacesAndNewlines)
                    if href.hasPrefix("http://") || href.hasPrefix("https://") {
                        links.append(href)
                    }
                }
            }
        }
        var cleaned = rawHTML
        for pat in [#"(?is)<style[^>]*>.*?</style>"#, #"(?is)<script[^>]*>.*?</script>"#, #"(?s)<!--.*?-->"#, #"<[^>]+>"#] {
            if let rx = try? NSRegularExpression(pattern: pat) {
                cleaned = rx.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: " ")
            }
        }
        cleaned = unescapeHTML(cleaned)
        return (cleaned, links)
    }

    static func extractPickupMetadata(text: String, emailDate: Date = Date()) -> PickupMetadata {
        let src = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let nsRange = NSRange(src.startIndex..., in: src)

        var pickupCode: String?
        for rx in pickupCodeRxs {
            for m in rx.matches(in: src, range: nsRange) {
                guard let r = Range(m.range(at: 1), in: src),
                      let fullR = Range(m.range(at: 0), in: src) else { continue }
                let cand = String(src[r]).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if pickupBadWords.contains(cand) { continue }
                if !cand.contains(where: \.isNumber) { continue }
                if cand.range(of: #"^202[4-9]$"#, options: .regularExpression) != nil,
                   !String(src[fullR]).lowercased().contains("pin") {
                    continue
                }
                pickupCode = cand
                break
            }
            if pickupCode != nil { break }
        }

        let isoFmt = ISO8601DateFormatter()
        isoFmt.formatOptions = [.withInternetDateTime]

        var deadlineISO: String?
        if let rx = deadlineNumRx, let m = rx.firstMatch(in: src, range: nsRange),
           let r1 = Range(m.range(at: 1), in: src),
           let r2 = Range(m.range(at: 2), in: src),
           let dd = Int(src[r1]), let mm = Int(src[r2]),
           (1...12).contains(mm), (1...31).contains(dd) {
            let yy = m.range(at: 3).location != NSNotFound ? Range(m.range(at: 3), in: src).map { String(src[$0]) } : nil
            if let dt = resolveYear(month: mm, day: dd, yearRaw: yy, refDate: emailDate) {
                deadlineISO = isoFmt.string(from: dt)
            }
        }

        if deadlineISO == nil, let rx = deadlineWordRx, let m = rx.firstMatch(in: src, range: nsRange),
           let r1 = Range(m.range(at: 1), in: src),
           let r2 = Range(m.range(at: 2), in: src),
           let dd = Int(src[r1]), (1...31).contains(dd) {
            let monKey = String(src[r2]).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            if let mm = frMonths[monKey] {
                let yy = m.range(at: 3).location != NSNotFound ? Range(m.range(at: 3), in: src).map { String(src[$0]) } : nil
                if let dt = resolveYear(month: mm, day: dd, yearRaw: yy, refDate: emailDate) {
                    deadlineISO = isoFmt.string(from: dt)
                }
            }
        }

        if deadlineISO == nil, let rx = deadlineDaysRx, let m = rx.firstMatch(in: src, range: nsRange),
           let r1 = Range(m.range(at: 1), in: src),
           let nb = Int(src[r1]), (1...45).contains(nb) {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(secondsFromGMT: 0)!
            if let d = cal.date(byAdding: .day, value: nb, to: emailDate),
               let at18 = cal.date(bySettingHour: 18, minute: 0, second: 0, of: d) {
                deadlineISO = isoFmt.string(from: at18)
            }
        }

        var pickupLocation: String?
        for rx in pickupLocationRxs {
            if let m = rx.firstMatch(in: src, range: nsRange),
               let r = Range(m.range(at: 1), in: src),
               let cleaned = cleanPickupLocation(String(src[r])) {
                pickupLocation = cleaned
                break
            }
        }

        return PickupMetadata(
            pickupCode: pickupCode,
            pickupDeadlineISO: deadlineISO,
            pickupLocation: pickupLocation,
            deliveryWindow: DirectTrackingEngine.extraireInfosLivreurDepuisTexte(src).creneau,
            stopsRemaining: DirectTrackingEngine.extraireInfosLivreurDepuisTexte(src).arrets
        )
    }

    /// Parse un message e-mail unique (depuis Gmail API ou collage manuel) et retourne les colis détectés.
    static func parseMessage(
        sender: String,
        subject: String,
        bodyText: String,
        htmlBody: String = "",
        emailDate: Date = Date(),
        permissiveForPaste: Bool = false
    ) -> [GmailParcelDTO] {
        if !permissiveForPaste && estLivraisonExclue(sender: sender, subject: subject) {
            return []
        }
        var links: [String] = []
        var parts: [String] = []
        if !bodyText.isEmpty {
            parts.append(unescapeHTML(bodyText))
            if let inlineUrlRx {
                let r = NSRange(bodyText.startIndex..., in: bodyText)
                for m in inlineUrlRx.matches(in: bodyText, range: r) {
                    if let rr = Range(m.range, in: bodyText) {
                        links.append(String(bodyText[rr]))
                    }
                }
            }
        }
        if !htmlBody.isEmpty {
            let cleaned = cleanHTMLPreservingLinks(htmlBody)
            parts.append(cleaned.text)
            links.append(contentsOf: cleaned.links)
        }
        let combinedBody = String(parts.joined(separator: "\n")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .prefix(20_000))
        let haystack = "\(subject)\n\(combinedBody)"
        let hayLower = haystack.lowercased()
        let isShipping = permissiveForPaste || matchesShippingWords(subject)
        let hasShippingContext = isShipping || matchesShippingWords(hayLower)

        let isoFmt = ISO8601DateFormatter()
        isoFmt.formatOptions = [.withInternetDateTime]
        let isoDate = isoFmt.string(from: emailDate)

        let merchant = inferMerchant(sender: sender, subject: subject)
        let title = extractProductName(
            subject: subject,
            bodyText: combinedBody,
            htmlBody: htmlBody,
            merchant: merchant
        )
        let pickup = extractPickupMetadata(text: haystack, emailDate: emailDate)
        let liveLink = extractLiveTrackingLink(links)
        let podMeta = extractDeliveryPhoto(htmlBody: htmlBody, plainText: haystack, links: links)

        var byCode: [String: GmailParcelDTO] = [:]

        func register(_ rawCode: String, forcedCarrier: String?) {
            let code = Transporteur.normaliser(rawCode)
            guard !looksLikeFalsePositive(code), code.contains(where: \.isNumber) else { return }
            if let existing = byCode[code] {
                byCode[code] = GmailParcelDTO(
                    tracking_number: existing.tracking_number,
                    carrier: existing.carrier,
                    carrier_name: existing.carrier_name,
                    merchant: existing.merchant,
                    title: existing.title,
                    email_subject: existing.email_subject,
                    email_date: existing.email_date,
                    tracking_url: existing.tracking_url,
                    pickup_code: existing.pickup_code ?? pickup.pickupCode,
                    pickup_deadline: existing.pickup_deadline ?? pickup.pickupDeadlineISO,
                    pickup_location: existing.pickup_location ?? pickup.pickupLocation,
                    pickup_lat: existing.pickup_lat,
                    pickup_lon: existing.pickup_lon,
                    delivery_window: existing.delivery_window ?? pickup.deliveryWindow,
                    stops_remaining: existing.stops_remaining ?? pickup.stopsRemaining,
                    live_tracking_url: existing.live_tracking_url ?? liveLink,
                    pod_photo_url: existing.pod_photo_url ?? podMeta.photoURL,
                    pod_portal_url: existing.pod_portal_url ?? podMeta.portalURL,
                    pod_photo_data_base64: existing.pod_photo_data_base64,
                    pod_caption: existing.pod_caption ?? podMeta.caption
                )
                return
            }

            var carrier = Transporteur.detecter(code)
            if let forced = forcedCarrier, carrier.id == "other" {
                carrier = Transporteur.trouver(forced)
            }
            if carrier.id == "other", let hint = inferCarrierFromContext("\(sender) \(subject) \(haystack)") {
                carrier = Transporteur.trouver(hint)
            }
            if carrier.id == "other" && !isShipping {
                return
            }

            byCode[code] = GmailParcelDTO(
                tracking_number: code,
                carrier: carrier.id,
                carrier_name: carrier.nom,
                merchant: merchant,
                title: title,
                email_subject: String(subject.prefix(120)),
                email_date: isoDate,
                tracking_url: carrier.url(pour: code)?.absoluteString,
                pickup_code: pickup.pickupCode,
                pickup_deadline: pickup.pickupDeadlineISO,
                pickup_location: pickup.pickupLocation,
                pickup_lat: nil,
                pickup_lon: nil,
                delivery_window: pickup.deliveryWindow,
                stops_remaining: pickup.stopsRemaining,
                live_tracking_url: liveLink,
                pod_photo_url: podMeta.photoURL,
                pod_portal_url: podMeta.portalURL,
                pod_photo_data_base64: nil,
                pod_caption: podMeta.caption
            )
        }

        for code in extractCodesFromLinks(links) {
            register(code, forcedCarrier: nil)
        }

        let nsHay = NSRange(haystack.startIndex..., in: haystack)
        for rule in extractionRules {
            if rule.requiresContext && !hasShippingContext { continue }
            if rule.requiresContext && rule.forcedCarrier == "mondialrelay" && !hayLower.contains("mondial") { continue }
            if rule.requiresContext && rule.forcedCarrier == "dpd" && !hayLower.contains("dpd") { continue }
            if rule.requiresContext && rule.forcedCarrier == "gls" && !hayLower.contains("gls") { continue }
            for m in rule.regex.matches(in: haystack, range: nsHay) {
                if let r = Range(m.range(at: 1), in: haystack) {
                    register(String(haystack[r]), forcedCarrier: rule.forcedCarrier)
                }
            }
        }

        return Array(byCode.values)
    }

    /// Extrait un ou plusieurs colis depuis un e-mail ou SMS collé manuellement (sans OAuth requis).
    static func parsePastedText(_ raw: String) -> [GmailParcelDTO] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lines = trimmed.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var sender = ""
        var subject = ""
        for line in lines.prefix(6) {
            let low = line.lowercased()
            if sender.isEmpty && (low.hasPrefix("de :") || low.hasPrefix("de:") || low.hasPrefix("from:")) {
                sender = line.components(separatedBy: ":").dropFirst().joined(separator: ":").trimmingCharacters(in: .whitespaces)
            } else if subject.isEmpty && (low.hasPrefix("objet :") || low.hasPrefix("objet:") || low.hasPrefix("subject:")) {
                subject = line.components(separatedBy: ":").dropFirst().joined(separator: ":").trimmingCharacters(in: .whitespaces)
            }
        }
        if subject.isEmpty {
            subject = lines.first(where: { !$0.isEmpty && $0.count <= 90 }) ?? "E-mail collé"
        }
        return parseMessage(
            sender: sender,
            subject: subject,
            bodyText: trimmed,
            htmlBody: trimmed.contains("<a ") || trimmed.contains("<img ") || trimmed.contains("<html") ? trimmed : "",
            emailDate: Date(),
            permissiveForPaste: true
        )
    }

    /// Parse un deep link `kargo://import-email` (depuis Raccourcis iOS / Apple Mail / Gmail).
    /// Supporte `text`, `subject`/`objet`, `body`/`corps`, `sender`/`from`/`de`, `html`, ou un texte de secours (presse-papiers).
    static func parseImportEmailURL(_ url: URL, fallbackText: String? = nil) -> [GmailParcelDTO] {
        guard url.scheme?.lowercased() == "kargo",
              url.host?.lowercased() == "import-email" else {
            return []
        }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []

        func value(for names: [String]) -> String {
            for name in names {
                if let v = items.first(where: { $0.name.lowercased() == name })?.value {
                    let trimmed = v.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
            return ""
        }

        let textParam = value(for: ["text", "texte", "email", "content"])
        let subject = value(for: ["subject", "objet", "title"])
        let body = value(for: ["body", "corps", "message"])
        let sender = value(for: ["sender", "from", "de"])
        let html = value(for: ["html"])

        if !subject.isEmpty || !body.isEmpty || !html.isEmpty {
            let combinedBody = body.isEmpty ? textParam : body
            return parseMessage(
                sender: sender,
                subject: subject.isEmpty ? "E-mail importé" : subject,
                bodyText: combinedBody,
                htmlBody: html,
                emailDate: Date(),
                permissiveForPaste: true
            )
        }

        if !textParam.isEmpty {
            return parsePastedText(textParam)
        }

        if let fallback = fallbackText?.trimmingCharacters(in: .whitespacesAndNewlines), !fallback.isEmpty {
            return parsePastedText(fallback)
        }

        return []
    }

    /// Extrait une photo de preuve de livraison (POD) depuis un e-mail HTML ou texte, en filtrant logos, icônes et pixels espions.
    static func extractDeliveryPhoto(htmlBody: String, plainText: String, links: [String]) -> DeliveryPhotoMetadata {
        var bestPhotoURL: String?
        var bestScore = 0
        var bestCaption: String?
        var portalURL: String?

        let hasDeliveryContext: Bool = {
            guard let rx = deliveryContextRx else { return false }
            return rx.firstMatch(in: plainText, range: NSRange(plainText.startIndex..., in: plainText)) != nil
        }()

        let strongPodKeywords = [
            "pod", "epod", "proof", "preuve", "delivery-photo", "delivery_photo", "deliveryphoto",
            "safeplace", "safe-place", "safe_place", "doorstep", "drop-photo", "drop_photo",
            "parcel-photo", "parcel_photo", "photo-livraison", "photo_livraison", "livreur"
        ]
        let photoHostHints = [
            "amazon", "cloudfront", "s3.amazonaws", "storage.googleapis", "blob.core.windows",
            "dpd", "chronopost", "laposte", "colisprive", "evri", "hermes", "ups", "fedex",
            "dhl", "gls", "postnl", "bpost", "inpost", "mondialrelay", "vinted", "cainiao"
        ]

        if !htmlBody.isEmpty, let imgTagRx, let imgSrcRx {
            let fullNS = NSRange(htmlBody.startIndex..., in: htmlBody)
            for match in imgTagRx.matches(in: htmlBody, range: fullNS).prefix(80) {
                guard let tagRange = Range(match.range, in: htmlBody) else { continue }
                let tag = String(htmlBody[tagRange])
                let nsTag = NSRange(tag.startIndex..., in: tag)
                guard let sm = imgSrcRx.firstMatch(in: tag, range: nsTag),
                      let sr = Range(sm.range(at: 1), in: tag) else { continue }
                let src = unescapeHTML(String(tag[sr])).trimmingCharacters(in: .whitespacesAndNewlines)
                guard DirectTrackingEngine.estURLPhotoLivraisonValide(src) else { continue }

                // Filtre dimensions HTML explicitement trop petites (pixels espions, icônes, avatars)
                if let wm = imgWidthRx?.firstMatch(in: tag, range: nsTag),
                   let wr = Range(wm.range(at: 1), in: tag),
                   let w = Int(tag[wr]), w < 120 {
                    continue
                }
                if let hm = imgHeightRx?.firstMatch(in: tag, range: nsTag),
                   let hr = Range(hm.range(at: 1), in: tag),
                   let h = Int(tag[hr]), h < 100 {
                    continue
                }

                var alt = ""
                if let am = imgAltRx?.firstMatch(in: tag, range: nsTag),
                   let ar = Range(am.range(at: 1), in: tag) {
                    alt = unescapeHTML(String(tag[ar])).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                let altLow = alt.lowercased()
                let srcLow = src.lowercased()
                if ["logo", "icon", "facebook", "instagram", "twitter", "app store", "google play", "banner", "brand"].contains(where: { altLow.contains($0) }) {
                    continue
                }

                var score = 0
                if strongPodKeywords.contains(where: { srcLow.contains($0) || altLow.contains($0) }) {
                    score += 5
                }
                if ["photo", "image", "picture", "livraison", "delivery", "delivered", "livr", "colis", "parcel", "porte", "door", "boite", "mailbox"].contains(where: { altLow.contains($0) }) {
                    score += 3
                }
                if DirectTrackingEngine.estURLImageDirecte(src) {
                    score += 2
                }
                if photoHostHints.contains(where: { srcLow.contains($0) }) {
                    score += 1
                }
                if hasDeliveryContext {
                    score += 1
                }

                // Exige un vrai signal POD (éviter d'attraper des vignettes produits génériques dans un e-mail de commande)
                let hasPodReason = strongPodKeywords.contains(where: { srcLow.contains($0) || altLow.contains($0) })
                    || (hasDeliveryContext && (altLow.contains("photo") || altLow.contains("livraison") || altLow.contains("delivery") || altLow.contains("door") || altLow.contains("porte") || srcLow.contains("photo")))
                guard hasPodReason, score > bestScore else { continue }
                bestScore = score
                bestPhotoURL = src
                if alt.count >= 4 && alt.count <= 120 {
                    bestCaption = alt
                }
            }
        }

        // Vérifie aussi les liens directs (utile pour e-mails texte ou collage manuel d'un lien POD)
        for rawLink in links {
            let link = unescapeHTML(rawLink).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;)>]\"'")))
            guard DirectTrackingEngine.estURLPhotoLivraisonValide(link) else { continue }
            let low = link.lowercased()
            let isPodLink = strongPodKeywords.contains(where: { low.contains($0) })
                || (hasDeliveryContext && (low.contains("photo") || low.contains("proof") || low.contains("preuve") || low.contains("pod")))
            guard isPodLink else { continue }
            if DirectTrackingEngine.estURLImageDirecte(link) {
                if bestPhotoURL == nil {
                    bestPhotoURL = link
                }
            } else if portalURL == nil {
                portalURL = link
            }
        }

        if bestCaption == nil, bestPhotoURL != nil {
            bestCaption = inferDeliveryPhotoCaption(plainText)
        }

        return DeliveryPhotoMetadata(photoURL: bestPhotoURL, portalURL: portalURL, caption: bestCaption)
    }

    private static func inferDeliveryPhotoCaption(_ text: String) -> String? {
        let low = text.lowercased()
        if low.contains("boîte aux lettres") || low.contains("boite aux lettres") || low.contains("mailbox") {
            return "Déposé dans la boîte aux lettres"
        }
        if low.contains("devant la porte") || low.contains("front door") || low.contains("porch") || low.contains("pas de porte") {
            return "Déposé devant la porte"
        }
        if low.contains("voisin") || low.contains("neighbour") || low.contains("neighbor") {
            return "Remis à un voisin"
        }
        if low.contains("gardien") || low.contains("concierge") || low.contains("accueil") || low.contains("reception") {
            return "Remis à l'accueil / gardien"
        }
        if low.contains("lieu sûr") || low.contains("lieu sur") || low.contains("safe place") {
            return "Déposé en lieu sûr"
        }
        return "Photo prise par le livreur"
    }

    static func looksLikeFalsePositive(_ candidate: String) -> Bool {
        let c = Transporteur.normaliser(candidate)
        if c.count < 8 || c.count > 26 { return true }
        if c.allSatisfy(\.isLetter) { return true }
        if Set(c).count <= 2 { return true }
        let badWords = [
            "TRACKING", "DELIVERY", "SHIPMENT", "PACKAGE", "CONFIRMED",
            "EXPEDITION", "LIVRAISON", "COMMANDES", "HTTPSWWW", "INVOICE",
            "FACTURE", "RECEIPT", "SUPPORT",
        ]
        if badWords.contains(where: { c.contains($0) }) { return true }
        if c.range(of: #"^0[1-7]\d{8}$"#, options: .regularExpression) != nil { return true }
        if c.range(of: #"^202\d[01]\d[0-3]\d$"#, options: .regularExpression) != nil { return true }
        if c.range(of: #"^202\d\d{6}$"#, options: .regularExpression) != nil { return true }
        return false
    }

    // MARK: - Helpers internes

    private static func matchMerchantDomain(_ text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        for (rx, label) in merchantDomains {
            if rx.firstMatch(in: text, range: range) != nil {
                return label
            }
        }
        return nil
    }

    private static func matchesShippingWords(_ text: String) -> Bool {
        guard let rx = subjectShippingRx else { return false }
        return rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func extractCodesFromLinks(_ links: [String]) -> [String] {
        var results: [String] = []
        for link in links {
            let decoded = link.removingPercentEncoding ?? link
            guard let comps = URLComponents(string: decoded),
                  let host = comps.host?.lowercased(),
                  knownTrackingHosts.contains(where: { host.contains($0) }) else {
                continue
            }
            for item in comps.queryItems ?? [] {
                guard urlTrackingParams.contains(item.name.lowercased()), let val = item.value else { continue }
                for part in val.components(separatedBy: CharacterSet(charactersIn: ",; \t\n")) {
                    let code = Transporteur.normaliser(part)
                    if !code.isEmpty && !looksLikeFalsePositive(code) {
                        results.append(code)
                    }
                }
            }
            if let pathRx = urlPathRx,
               let m = pathRx.firstMatch(in: comps.path, range: NSRange(comps.path.startIndex..., in: comps.path)),
               let r = Range(m.range(at: 1), in: comps.path) {
                let code = Transporteur.normaliser(String(comps.path[r]))
                if !code.isEmpty && !looksLikeFalsePositive(code) {
                    results.append(code)
                }
            }
        }
        return results
    }

    private static func extractLiveTrackingLink(_ links: [String]) -> String? {
        let liveMarkers = ["predict", "live", "map", "tour", "livreur", "follow", "trace.dpd", "chronopost.fr/tracking", "gls-group.com", "track.amazon", "colisprive.com"]
        for link in links {
            let decoded = (link.removingPercentEncoding ?? link).trimmingCharacters(in: .whitespacesAndNewlines)
            let low = decoded.lowercased()
            guard low.hasPrefix("https://") || low.hasPrefix("http://") else { continue }
            if liveMarkers.contains(where: { low.contains($0) }) {
                return decoded
            }
        }
        return nil
    }

    private static func resolveYear(month: Int, day: Int, yearRaw: String?, refDate: Date) -> Date? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let refYear = cal.component(.year, from: refDate)
        var year = refYear
        if let raw = yearRaw, var parsed = Int(raw) {
            if parsed < 100 { parsed += 2000 }
            year = parsed
        }
        var comps = DateComponents(year: year, month: month, day: day, hour: 18, minute: 0, second: 0)
        guard var candidate = cal.date(from: comps) else { return nil }
        if yearRaw == nil, let threshold = cal.date(byAdding: .day, value: -30, to: refDate), candidate < threshold {
            comps.year = year + 1
            candidate = cal.date(from: comps) ?? candidate
        }
        return candidate
    }

    private static func cleanPickupLocation(_ raw: String) -> String? {
        var loc = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -:;,.•"))
        let stops = [" vous ", " munissez", " merci", " votre colis", " code ", " horaires", " ouvert", " cliquez", " http"]
        for stop in stops {
            if let r = loc.lowercased().range(of: stop) {
                let dist = loc.distance(from: loc.startIndex, to: r.lowerBound)
                if dist > 8 {
                    loc = String(loc[..<r.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: " -:;,.•"))
                }
            }
        }
        guard loc.count >= 4 else { return nil }
        return String(loc.prefix(90))
    }

    private static func cleanTitle(subject: String, merchant: String) -> String {
        var s = subject.replacingOccurrences(of: #"^(?i)(Re:|Fwd:|TR:)\s*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        if s.count > 64 {
            s = String(s.prefix(61)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return s.isEmpty ? "Colis \(merchant)" : s
    }

    // MARK: - Extraction automatique du vrai nom de produit / colis

    private static let jsonLdScriptRx = try? NSRegularExpression(
        pattern: #"(?is)<script[^>]*type\s*=\s*["']application/ld\+json["'][^>]*>(.*?)</script>"#
    )

    private static let subjectQuotedProductRxs: [NSRegularExpression] = [
        // Amazon / Leboncoin / Vinted / Fnac : guillemets français ou anglais
        try? NSRegularExpression(pattern: #"[«“"']([^»”"'\n\r]{3,78})[»”"']"#, options: []),
        // "Votre commande Amazon.fr concernant AirPods Pro 3 a été expédiée"
        try? NSRegularExpression(
            pattern: #"(?i)(?:concernant|contenant|pour\s+l['’]article|article\s*:|produit\s*:|objet\s*:|order\s+of|shipped\s*:|delivered\s*:|exp[eé]di[eé]\s*:|livr[eé]\s*:)\s*[«“"']?([^»”"'\n\r|;]{3,78})"#,
            options: []
        ),
    ].compactMap { $0 }

    private static let bodyProductRxs: [NSRegularExpression] = [
        // Labels explicites FR/EN dans le corps de l'e-mail
        try? NSRegularExpression(
            pattern: #"(?im)(?:^|[\n\r•|])\s*(?:article(?:s)?|produit(?:s)?|d[eé]signation|contenu(?:\s+du\s+colis)?|votre\s+achat|votre\s+article|ordered\s+item|item\s+shipped|product\s+name|item\s+name|you\s+ordered)\s*[:\-–]\s*[«“"']?([^\n\r|;•<»”"']{3,82})"#,
            options: []
        ),
        // Ligne de récapitulatif quantité : "1 x AirPods Pro 3 (USB-C)" ou "Qté : 1 - Clavier Keychron K3"
        try? NSRegularExpression(
            pattern: #"(?m)(?:^|[\n\r•|])\s*(?:[1-9]\s*[x×]|qt[eé]\s*:?\s*[1-9]\s*[-–·:])\s*([A-ZÀ-Ý0-9][^\n\r|;•<€$£]{3,78})"#,
            options: []
        ),
        // Formulation narrative : "Votre colis contenant ... a été expédié"
        try? NSRegularExpression(
            pattern: #"(?i)(?:colis\s+contenant|commande\s+contenant|achat\s+de|vous\s+avez\s+achet[eé]|you\s+bought|shipment\s+contains)\s*[«“"']?([^\n\r.!?;•<»”"']{3,78})"#,
            options: []
        ),
    ].compactMap { $0 }

    private static let htmlProductElementRx = try? NSRegularExpression(
        pattern: #"(?is)<(?:a|span|div|td|p|h[1-6]|strong)\b[^>]*(?:class|id|data-testid)\s*=\s*["'][^"']*(?:product[-_]?name|product[-_]?title|item[-_]?name|item[-_]?title|order[-_]?item[-_]?title|article[-_]?title|article[-_]?name)[^"']*["'][^>]*>(.*?)</(?:a|span|div|td|p|h[1-6]|strong)>"#
    )

    private static let genericSubjectNoisePatterns: [String] = [
        #"^(?i)(?:re|fwd|tr)\s*:\s*"#,
        #"(?i)\b(?:votre|your|ton|ta)\s+(?:commande|colis|envoi|livraison|achat|exp[eé]dition|order|parcel|package|shipment|delivery)\b"#,
        #"(?i)\b(?:n[°o]\.?|num[eé]ro|#)\s*[A-Z0-9\-]{4,28}\b"#,
        #"(?i)\b(?:a\s+[eé]t[eé]\s+(?:exp[eé]di[eé]e?|livr[eé]e?|envoy[eé]e?|pris(?:e)?\s+en\s+charge|d[eé]pos[eé]e?))\b"#,
        #"(?i)\b(?:est\s+(?:en\s+cours\s+de\s+livraison|en\s+route|arriv[eé]e?|disponible|pr[eê]te?)(?:\s+(?:en\s+point\s+relais|au\s+point\s+relais|dans\s+votre\s+locker|au\s+locker))?)\b"#,
        #"(?i)\b(?:has\s+(?:been\s+)?(?:shipped|dispatched|delivered)|is\s+(?:on\s+its\s+way|out\s+for\s+delivery|ready\s+for\s+pickup))\b"#,
        #"(?i)\b(?:confirmation\s+d['’](?:exp[eé]dition|envoi|commande|achat)|suivi\s+de\s+(?:livraison|commande|colis)|notification\s+de\s+livraison|avis\s+d['’]exp[eé]dition|mise\s+[àa]\s+jour\s+de\s+livraison|shipping\s+confirmation|delivery\s+update|tracking\s+update)\b"#,
    ]

    /// Indique si un nom de colis est générique/bruit (ex: "Colis Colissimo", "Votre colis est en route", "Commande #12345")
    /// afin d'autoriser son enrichissement automatique sans jamais écraser un vrai nom produit ou un nom saisi par l'utilisateur.
    static func estNomGenerique(_ nom: String, transporteur: String = "", marchand: String = "") -> Bool {
        let trimmed = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 3 { return true }
        let low = trimmed.lowercased()

        if low == "e-mail collé" || low == "e-mail importé" || low == "colis" || low == "marchand" {
            return true
        }
        if low.hasPrefix("colis ") && trimmed.count <= 34 {
            let reste = low.dropFirst(6).trimmingCharacters(in: .whitespacesAndNewlines)
            if reste.isEmpty || reste == transporteur.lowercased() || reste == marchand.lowercased() || reste == "marchand" {
                return true
            }
            if matchMerchantDomain(String(reste)) != nil {
                return true
            }
        }
        if !transporteur.isEmpty && low == transporteur.lowercased() { return true }
        if !marchand.isEmpty && low == marchand.lowercased() { return true }

        // Pur numéro de commande ou numéro de suivi
        if trimmed.range(of: #"^(?i)(?:commande|order|ref|r[eé]f[eé]rence|suivi|colis|n[°o]\.?|#|\s|[0-9\-_A-Z]{6,26})+$"#, options: .regularExpression) != nil,
           !trimmed.contains(where: { $0.isLowercase && $0.isLetter }) || low.hasPrefix("commande ") || low.hasPrefix("order ") {
            return true
        }

        // Phrases purement logistiques sans nom d'article
        let stripped = stripShippingNoise(trimmed, merchant: marchand)
        if stripped.count < 3 {
            return true
        }
        let genericPhrases = [
            "votre colis", "your package", "your parcel", "your order", "votre commande",
            "suivi de votre", "en cours de livraison", "disponible en point relais",
            "confirmation d'expédition", "confirmation d’expédition", "avis de passage",
            "livraison prévue", "livraison programmée", "colis expédié", "colis livré",
            "order shipped", "order delivered", "out for delivery", "shipping confirmation",
            "delivery notification", "tracking number", "numéro de suivi",
        ]
        if genericPhrases.contains(where: { low == $0 || (low.contains($0) && stripped.count < 5) }) {
            return true
        }
        return false
    }

    /// Extrait le meilleur nom de produit / colis depuis JSON-LD Schema.org, l'objet, le corps texte et le HTML.
    static func extractProductName(
        subject: String,
        bodyText: String,
        htmlBody: String = "",
        merchant: String
    ) -> String {
        // 1. JSON-LD Schema.org (Order / ParcelDelivery) — source la plus fiable (Amazon, Apple, Fnac, Shopify, Zalando…)
        let jsonLdNames = extractProductNamesFromJSONLD(htmlBody)
        if let formatted = formatProductList(jsonLdNames, merchant: merchant) {
            return formatted
        }

        // 2. Motifs explicites dans l'objet (guillemets, "concernant ...", "Expédié : ...")
        for rx in subjectQuotedProductRxs {
            let ns = NSRange(subject.startIndex..., in: subject)
            for m in rx.matches(in: subject, range: ns) {
                if let r = Range(m.range(at: 1), in: subject),
                   let cand = sanitizeProductCandidate(String(subject[r]), merchant: merchant) {
                    return cand
                }
            }
        }

        // 3. Motifs structurés dans le corps texte (Article :, Produit :, 1 x ..., contenant ...)
        if !bodyText.isEmpty {
            let limitedBody = String(bodyText.prefix(12_000))
            let ns = NSRange(limitedBody.startIndex..., in: limitedBody)
            for rx in bodyProductRxs {
                for m in rx.matches(in: limitedBody, range: ns).prefix(5) {
                    if let r = Range(m.range(at: 1), in: limitedBody),
                       let cand = sanitizeProductCandidate(String(limitedBody[r]), merchant: merchant) {
                        return cand
                    }
                }
            }
        }

        // 4. Balises HTML portant explicitement une classe product-name / item-title
        if !htmlBody.isEmpty, let rx = htmlProductElementRx {
            let limitedHTML = String(htmlBody.prefix(40_000))
            let ns = NSRange(limitedHTML.startIndex..., in: limitedHTML)
            var htmlNames: [String] = []
            for m in rx.matches(in: limitedHTML, range: ns).prefix(6) {
                if let r = Range(m.range(at: 1), in: limitedHTML) {
                    let rawInner = cleanHTMLPreservingLinks(String(limitedHTML[r])).text
                    if let cand = sanitizeProductCandidate(rawInner, merchant: merchant) {
                        htmlNames.append(cand)
                    }
                }
            }
            if let formatted = formatProductList(htmlNames, merchant: merchant) {
                return formatted
            }
        }

        // 5. Nettoyage intelligent de l'objet si celui-ci contient un vrai nom hors bruit logistique
        let cleanedSubject = stripShippingNoise(subject, merchant: merchant)
        if let cand = sanitizeProductCandidate(cleanedSubject, merchant: merchant) {
            return cand
        }

        // 6. Repli propre (jamais une phrase de 64 caractères incompréhensible si purement générique)
        let fallback = cleanTitle(subject: subject, merchant: merchant)
        if estNomGenerique(fallback, marchand: merchant) && merchant != "Marchand" {
            return "Colis \(merchant)"
        }
        return fallback
    }

    /// Repli optionnel ultra-léger via Gemini (uniquement si l'utilisateur possède déjà sa clé Gemini dans le Trousseau
    /// et qu'un ou plusieurs e-mails n'ont pas révélé de nom produit clair localement). Borné à 4 colis max, timeout 7 s.
    static func affinerNomsAvecGeminiSiNecessaire(_ parcels: [GmailParcelDTO]) async -> [GmailParcelDTO] {
        guard !KargoRuntime.estModeUITest else { return parcels }
        guard let apiKey = KeychainHelper.charger(compte: .geminiApiKey), !apiKey.isEmpty else {
            return parcels
        }
        let indicesGeneriques = parcels.indices.filter { idx in
            let p = parcels[idx]
            return estNomGenerique(p.title, transporteur: p.carrier_name, marchand: p.merchant)
                && !p.email_subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !indicesGeneriques.isEmpty else { return parcels }

        let cibles = Array(indicesGeneriques.prefix(4))
        let lignes = cibles.enumerated().map { pos, idx in
            let p = parcels[idx]
            return "\(pos): marchand=\(p.merchant) | transporteur=\(p.carrier_name) | objet=\(p.email_subject)"
        }.joined(separator: "\n")

        let prompt = """
        Pour chaque ligne d'e-mail de livraison ci-dessous, extrais uniquement le nom court du produit/colis (max 45 caractères, sans mention d'expédition ni numéro de commande).
        Si aucun nom de produit réel n'apparaît dans la ligne, renvoie null pour cet index.
        Réponds STRICTEMENT en JSON valide de la forme {"names":{"0":"AirPods Pro 3","1":null}}.
        \(lignes)
        """

        let payload: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": [
                "temperature": 0.1,
                "maxOutputTokens": 180,
                "responseMimeType": "application/json",
            ],
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload),
              let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-lite:generateContent") else {
            return parcels
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = bodyData

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 7
        let session = URLSession(configuration: cfg)

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let rawJSON = parts.first?["text"] as? String,
              let parsedData = rawJSON.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: parsedData) as? [String: Any],
              let namesMap = parsed["names"] as? [String: Any] else {
            return parcels
        }

        var result = parcels
        for (pos, idx) in cibles.enumerated() {
            guard let rawName = namesMap["\(pos)"] as? String,
                  let clean = sanitizeProductCandidate(rawName, merchant: result[idx].merchant) else {
                continue
            }
            let p = result[idx]
            result[idx] = GmailParcelDTO(
                tracking_number: p.tracking_number,
                carrier: p.carrier,
                carrier_name: p.carrier_name,
                merchant: p.merchant,
                title: clean,
                email_subject: p.email_subject,
                email_date: p.email_date,
                tracking_url: p.tracking_url,
                pickup_code: p.pickup_code,
                pickup_deadline: p.pickup_deadline,
                pickup_location: p.pickup_location,
                pickup_lat: p.pickup_lat,
                pickup_lon: p.pickup_lon,
                delivery_window: p.delivery_window,
                stops_remaining: p.stops_remaining,
                live_tracking_url: p.live_tracking_url,
                pod_photo_url: p.pod_photo_url,
                pod_portal_url: p.pod_portal_url,
                pod_photo_data_base64: p.pod_photo_data_base64,
                pod_caption: p.pod_caption
            )
        }
        return result
    }

    private static func extractProductNamesFromJSONLD(_ htmlBody: String) -> [String] {
        guard !htmlBody.isEmpty, let rx = jsonLdScriptRx else { return [] }
        let ns = NSRange(htmlBody.startIndex..., in: htmlBody)
        var collected: [String] = []
        for m in rx.matches(in: htmlBody, range: ns).prefix(8) {
            guard let r = Range(m.range(at: 1), in: htmlBody) else { continue }
            let raw = unescapeHTML(String(htmlBody[r])).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) else { continue }
            collectJSONLDNames(from: obj, into: &collected, insideProductNode: false)
        }
        return collected
    }

    private static func collectJSONLDNames(from node: Any, into out: inout [String], insideProductNode: Bool) {
        if let arr = node as? [Any] {
            for item in arr {
                collectJSONLDNames(from: item, into: &out, insideProductNode: insideProductNode)
            }
            return
        }
        guard let dict = node as? [String: Any] else { return }
        let typeStr = (dict["@type"] as? String)?.lowercased() ?? ""
        let isProductType = typeStr == "product" || typeStr == "offer" || insideProductNode
        let isExcludedType = typeStr == "organization" || typeStr == "person" || typeStr == "postaladdress" || typeStr == "deliverymethod"

        if isProductType && !isExcludedType, let name = dict["name"] as? String {
            out.append(name)
        }

        for key in ["itemShipped", "orderedItem", "itemOffered", "acceptedOffer", "product"] {
            if let child = dict[key] {
                collectJSONLDNames(from: child, into: &out, insideProductNode: true)
            }
        }
        for key in ["partOfOrder", "@graph"] {
            if let child = dict[key] {
                collectJSONLDNames(from: child, into: &out, insideProductNode: false)
            }
        }
    }

    private static func formatProductList(_ rawNames: [String], merchant: String) -> String? {
        var uniques: [String] = []
        var seen = Set<String>()
        for raw in rawNames {
            guard let clean = sanitizeProductCandidate(raw, merchant: merchant) else { continue }
            let key = clean.lowercased()
            if !seen.contains(key) {
                seen.insert(key)
                uniques.append(clean)
            }
        }
        guard let first = uniques.first else { return nil }
        if uniques.count == 1 {
            return first
        }
        let suffix = " (+\(uniques.count - 1))"
        let maxBase = max(12, 62 - suffix.count)
        let base = first.count > maxBase ? String(first.prefix(maxBase - 1)).trimmingCharacters(in: .whitespaces) + "…" : first
        return base + suffix
    }

    private static func stripShippingNoise(_ raw: String, merchant: String) -> String {
        var s = raw
        for pat in genericSubjectNoisePatterns {
            if let rx = try? NSRegularExpression(pattern: pat) {
                s = rx.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
            }
        }
        if !merchant.isEmpty && merchant != "Marchand" {
            let esc = NSRegularExpression.escapedPattern(for: merchant)
            if let rx = try? NSRegularExpression(pattern: "(?i)\\b\(esc)(?:\\.fr|\\.com)?\\b") {
                s = rx.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
            }
        }
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–—:;,.!?|•()[]«»\"'"))
        return s
    }

    private static func sanitizeProductCandidate(_ raw: String, merchant: String) -> String? {
        var s = unescapeHTML(raw)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–—:;,.!?|•«»\"'“”"))

        // Coupe proprement avant un prix ou une fin de phrase logistique
        let stopPatterns = [
            #"(?i)\s+(?:a\s+[eé]t[eé]\s+(?:exp[eé]di[eé]|livr[eé]|envoy[eé])|est\s+(?:en\s+cours|arriv[eé]|disponible)|has\s+(?:been\s+)?(?:shipped|delivered)|is\s+on\s+its\s+way)\b.*$"#,
            #"(?i)\s*[-–|]\s*(?:quantit[eé]|qt[eé]|qty|prix|price|total|statut|status|suivi|tracking)\b.*$"#,
            #"\s+\d{1,5}[,.]\d{2}\s*(?:€|EUR|\$|£).*$"#,
        ]
        for pat in stopPatterns {
            if let rx = try? NSRegularExpression(pattern: pat) {
                s = rx.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: " -–—:;,.!?|•«»\"'“”"))
            }
        }

        guard s.count >= 3 else { return nil }
        guard s.contains(where: \.isLetter) else { return nil }

        let low = s.lowercased()
        let bannedStarts = [
            "http://", "https://", "www.", "bonjour", "hello", "merci", "thank you",
            "cliquez", "click here", "suivre mon", "track your", "voir ma commande",
            "view your order", "code de retrait", "code pin", "point relais",
        ]
        if bannedStarts.contains(where: { low.hasPrefix($0) }) { return nil }
        if low.contains("@") && !low.contains(" ") { return nil }

        // Rejette si le candidat n'est qu'un nom de transporteur/marchand ou une phrase générique
        if !merchant.isEmpty && low == merchant.lowercased() { return nil }
        if estNomGenerique(s, marchand: merchant) { return nil }

        if s.count > 62 {
            s = String(s.prefix(59)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return s
    }

    private static func unescapeHTML(_ s: String) -> String {
        var out = s
        let entities: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
            ("&eacute;", "é"), ("&egrave;", "è"), ("&ecirc;", "ê"),
            ("&agrave;", "à"), ("&ccedil;", "ç"), ("&ocirc;", "ô"), ("&rsquo;", "’"),
        ]
        for (e, r) in entities {
            out = out.replacingOccurrences(of: e, with: r)
        }
        return out
    }
}
