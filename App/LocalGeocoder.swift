import Foundation
import MapKit
import CoreLocation

/// Géocodeur autonome Kargo 2.0 : table locale de hubs logistiques, Apple MapKit iOS 26
/// et fallback Nominatim OpenStreetMap avec cache disque persistant.
actor LocalGeocoder {
    static let shared = LocalGeocoder()

    private static let failureTTL: TimeInterval = 600
    private static let userAgent = "Kargo/2.0 (iOS-autonomous-parcel-tracker)"

    static let knownHubs: [String: (lat: Double, lon: Double)] = [
        "paris": (48.8566, 2.3522),
        "roissy": (49.0097, 2.5479),
        "roissy cdg": (49.0097, 2.5479),
        "roissy-en-france": (49.0040, 2.5177),
        "charleroi": (50.4108, 4.4446),
        "liege": (50.6326, 5.5797),
        "liège": (50.6326, 5.5797),
        "lyon": (45.7640, 4.8357),
        "marseille": (43.2965, 5.3698),
        "toulouse": (43.6047, 1.4442),
        "bordeaux": (44.8378, -0.5792),
        "lille": (50.6292, 3.0573),
        "nantes": (47.2184, -1.5536),
        "strasbourg": (48.5734, 7.7521),
        "nice": (43.7102, 7.2620),
        "rennes": (48.1173, -1.6778),
        "montpellier": (43.6108, 3.8767),
        "reims": (49.2583, 4.0317),
        "grenoble": (45.1885, 5.7245),
        "dijon": (47.3220, 5.0415),
        "orléans": (47.9029, 1.9093),
        "orleans": (47.9029, 1.9093),
        "tours": (47.3941, 0.6848),
        "clermont-ferrand": (45.7772, 3.0870),
        "gennevilliers": (48.9333, 2.3000),
        "chilly-mazarin": (48.7042, 2.3133),
        "corbas": (45.6679, 4.9016),
        "moissy-cramayel": (48.6275, 2.5936),
        "sénart": (48.6275, 2.5936),
        "senart": (48.6275, 2.5936),
        "cavaillon": (43.8376, 5.0372),
        "le havre": (49.4944, 0.1079),
        "shenzhen": (22.5431, 114.0579),
        "guangzhou": (23.1291, 113.2644),
        "shanghai": (31.2304, 121.4737),
        "hangzhou": (30.2741, 120.1551),
        "beijing": (39.9042, 116.4074),
        "hong kong": (22.3193, 114.1694),
        "yiwu": (29.3068, 120.0750),
        "dongguan": (23.0207, 113.7518),
        "zhengzhou": (34.7466, 113.6253),
        "amsterdam": (52.3676, 4.9041),
        "schiphol": (52.3105, 4.7683),
        "brussels": (50.8503, 4.3517),
        "bruxelles": (50.8503, 4.3517),
        "london": (51.5074, -0.1278),
        "londres": (51.5074, -0.1278),
        "frankfurt": (50.1109, 8.6821),
        "francfort": (50.1109, 8.6821),
        "leipzig": (51.3397, 12.3731),
        "cologne": (50.9375, 6.9603),
        "köln": (50.9375, 6.9603),
        "madrid": (40.4168, -3.7038),
        "barcelona": (41.3874, 2.1686),
        "barcelone": (41.3874, 2.1686),
        "milan": (45.4642, 9.1900),
        "milano": (45.4642, 9.1900),
        "memphis": (35.1495, -90.0490),
        "louisville": (38.2527, -85.7585),
        "new york": (40.7128, -74.0060),
        "chicago": (41.8781, -87.6298),
        "los angeles": (34.0522, -118.2437),
    ]

    private static let sortedHubs: [(String, (lat: Double, lon: Double))] = knownHubs.sorted { $0.key.count > $1.key.count }

    private static let streetAddressRegex = try? NSRegularExpression(
        pattern: #"(?<!\w)(?:rue|avenue|av\.?|boulevard|bd\.?|place|all[eé]e|chemin|impasse|route|cours|square|quai|passage|faubourg|street|road|str\.?|\d{5})(?!\w)"#,
        options: [.caseInsensitive]
    )

    private static let cleanPlaceRegex = try? NSRegularExpression(
        pattern: #"\b(HUB|PDC|PIC|PPDC|PFC|PLATEFORME|CENTRE DE TRI|AGENCE|DEPOT|DÉPÔT|FACILITY|SORTING CENTER|LOGISTICS)\b"#,
        options: [.caseInsensitive]
    )

    private static let stripRelayRegex = try? NSRegularExpression(
        pattern: #"^(?:point\s+relais|relais\s+pickup|amazon\s+locker|vinted\s+go\s+locker|locker\s+inpost|locker|consigne|bureau\s+de\s+poste|mondial\s+relay)\s*[:\-]?\s*"#,
        options: [.caseInsensitive]
    )

    private static let streetExtractRegex = try? NSRegularExpression(
        pattern: #"(\d{1,4}[A-Za-z]?\s+(?:bis|ter\s+)?(?:rue|avenue|av\.?|boulevard|bd\.?|place|all[eé]e|chemin|impasse|route|cours|square|quai|passage)[^;|\n]{4,80})"#,
        options: [.caseInsensitive]
    )

    private var cache: [String: [Double]] = [:]
    private var negativeCache: [String: Date] = [:]
    private var cacheLoaded = false
    private var lastNominatimRequest: Date = .distantPast
    private let session: URLSession
    private let cacheURL: URL

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 12
        self.session = URLSession(configuration: cfg)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheURL = caches.appendingPathComponent("kargo_geocode_cache_v1.json")
    }

    // --- Utilitaires purs (testables unitairement) ---

    static func cleanPlace(_ place: String) -> String {
        var s = place.trimmingCharacters(in: .whitespacesAndNewlines)
        if let rx = cleanPlaceRegex {
            let range = NSRange(s.startIndex..<s.endIndex, in: s)
            s = rx.stringByReplacingMatches(in: s, range: range, withTemplate: " ")
        }
        let parts = s.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return parts.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,.-/"))
    }

    static func stripRelayPrefix(_ place: String) -> String {
        var s = place.trimmingCharacters(in: .whitespacesAndNewlines)
        if let rx = stripRelayRegex {
            let range = NSRange(s.startIndex..<s.endIndex, in: s)
            s = rx.stringByReplacingMatches(in: s, range: range, withTemplate: "")
        }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: " ,.-/"))
    }

    static func looksLikeStreetAddress(_ text: String) -> Bool {
        guard let rx = streetAddressRegex else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return rx.firstMatch(in: text, range: range) != nil
    }

    static func matchKnownHub(_ raw: String) -> (lat: Double, lon: Double)? {
        let key = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = knownHubs[key] {
            return exact
        }
        for (hub, coords) in sortedHubs {
            let escaped = NSRegularExpression.escapedPattern(for: hub)
            if let rx = try? NSRegularExpression(pattern: "(?<!\\w)\(escaped)(?!\\w)", options: [.caseInsensitive]) {
                let range = NSRange(key.startIndex..<key.endIndex, in: key)
                if rx.firstMatch(in: key, range: range) != nil {
                    return coords
                }
            }
        }
        return nil
    }

    // --- Résolution asynchrone ---

    func geocode(_ place: String, exact: Bool = false) async -> (lat: Double, lon: Double)? {
        let rawTrimmed = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard rawTrimmed.count >= 2 else { return nil }

        var cleaned = Self.cleanPlace(rawTrimmed)
        if cleaned.count < 2 { cleaned = rawTrimmed }
        let key = cleaned.lowercased()

        let preferExact = exact || Self.looksLikeStreetAddress(cleaned)

        if !preferExact, let hub = Self.matchKnownHub(key) {
            return hub
        }

        if let hit = await lookup(query: cleaned) {
            return hit
        }

        let stripped = Self.stripRelayPrefix(cleaned)
        if !stripped.isEmpty, stripped.lowercased() != key, stripped.count >= 4 {
            if let hit = await lookup(query: stripped) {
                return hit
            }
        }

        if preferExact, let rx = Self.streetExtractRegex {
            let range = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
            if let match = rx.firstMatch(in: cleaned, range: range),
               let r = Range(match.range(at: 1), in: cleaned) {
                let extracted = String(cleaned[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if extracted.lowercased() != key, let hit = await lookup(query: extracted) {
                    return hit
                }
            }
        }

        return Self.matchKnownHub(key)
    }

    private func loadCacheIfNeeded() {
        guard !cacheLoaded else { return }
        cacheLoaded = true
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode([String: [Double]].self, from: data) else {
            return
        }
        cache = decoded.filter { $0.value.count == 2 }
    }

    private func saveCache() {
        if cache.count > 600 {
            let keysToDrop = Array(cache.keys.prefix(cache.count - 500))
            for k in keysToDrop { cache.removeValue(forKey: k) }
        }
        if let data = try? JSONEncoder().encode(cache) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    private func lookup(query: String) async -> (lat: Double, lon: Double)? {
        loadCacheIfNeeded()
        let key = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let cached = cache[key], cached.count == 2 {
            return (cached[0], cached[1])
        }
        if let exp = negativeCache[key] {
            if Date() < exp { return nil }
            negativeCache.removeValue(forKey: key)
        }

        // 1) Apple MapKit natif iOS 26 (rapide, privé, sans limite stricte 1 req/s)
        if let request = MKGeocodingRequest(addressString: query),
           let items = try? await request.mapItems,
           let coord = items.first?.location.coordinate {
            let lat = (coord.latitude * 1_000_000).rounded() / 1_000_000
            let lon = (coord.longitude * 1_000_000).rounded() / 1_000_000
            cache[key] = [lat, lon]
            saveCache()
            return (lat, lon)
        }

        // 2) Fallback Nominatim OpenStreetMap (throttlé à 1,05 s)
        if let nom = await nominatimLookup(query: query) {
            cache[key] = [nom.lat, nom.lon]
            saveCache()
            return nom
        }

        negativeCache[key] = Date().addingTimeInterval(Self.failureTTL)
        return nil
    }

    private func nominatimLookup(query: String) async -> (lat: Double, lon: Double)? {
        let now = Date()
        let nextAllowed = lastNominatimRequest.addingTimeInterval(1.05)
        if nextAllowed > now {
            let waitNs = UInt64(nextAllowed.timeIntervalSince(now) * 1_000_000_000)
            lastNominatimRequest = nextAllowed
            try? await Task.sleep(nanoseconds: waitNs)
        } else {
            lastNominatimRequest = now
        }

        var comps = URLComponents(string: "https://nominatim.openstreetmap.org/search")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "format", value: "jsonv2"),
            URLQueryItem(name: "limit", value: "1"),
        ]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("fr,en", forHTTPHeaderField: "Accept-Language")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = list.first,
              let latStr = first["lat"] as? String,
              let lonStr = first["lon"] as? String,
              let lat = Double(latStr),
              let lon = Double(lonStr) else {
            return nil
        }
        return ((lat * 1_000_000).rounded() / 1_000_000, (lon * 1_000_000).rounded() / 1_000_000)
    }
}
