import Foundation

/// Formateurs et parseurs de dates/nombres partagés, immuables et sûrs pour Swift 6 Concurrency.
/// Évite toute allocation répétée de DateFormatter / ISO8601DateFormatter / NumberFormatter.
enum KargoFormat {
    static let localeFR = Locale(identifier: "fr_FR")
    static let parisTZ = TimeZone(identifier: "Europe/Paris") ?? .current

    static let isoFractional: Date.ISO8601FormatStyle = .iso8601
        .year().month().day()
        .time(includingFractionalSeconds: true)
        .timeZone(separator: .colon)

    static let isoStandard: Date.ISO8601FormatStyle = .iso8601
        .year().month().day()
        .time(includingFractionalSeconds: false)
        .timeZone(separator: .colon)

    static let dateHeureMinuteSecondeFR: Date.FormatStyle = Date.FormatStyle(locale: localeFR, timeZone: parisTZ)
        .hour().minute().second()

    static let moisAnneeFR: Date.FormatStyle = Date.FormatStyle(locale: localeFR, timeZone: parisTZ)
        .month(.wide).year()

    static let moisAbregeFR: Date.FormatStyle = Date.FormatStyle(locale: localeFR, timeZone: parisTZ)
        .month(.abbreviated)

    private static let calendrierParis: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = parisTZ
        cal.locale = localeFR
        return cal
    }()

    /// Parse ISO-8601 (avec ou sans fractions de seconde).
    static func parseISO8601(_ raw: String) -> Date? {
        if let d = try? isoFractional.parse(raw) { return d }
        if let d = try? isoStandard.parse(raw) { return d }
        // Fallback pour chaînes ISO sans fuseau ou avec offset compact
        let simple = Date.ISO8601FormatStyle()
        if let d = try? simple.parse(raw) { return d }
        return nil
    }

    /// Formate une date en ISO-8601 avec fractions de seconde (compatible serveur Python).
    static func formatISO8601(_ date: Date) -> String {
        isoFractional.format(date)
    }

    /// Formate une date en ISO-8601 sans fractions de seconde.
    static func formatISO8601Simple(_ date: Date) -> String {
        isoStandard.format(date)
    }

    /// Parse "YYYY-MM-DD" en jour civil Europe/Paris (14:00 par défaut ou 00:00).
    static func parseJourISO(_ raw: String, heure: Int = 0) -> Date? {
        let prefix = raw.prefix(10)
        let parts = prefix.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]),
              (1...12).contains(m),
              (1...31).contains(d) else {
            return nil
        }
        var comps = DateComponents()
        comps.calendar = calendrierParis
        comps.timeZone = parisTZ
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = heure
        comps.minute = 0
        comps.second = 0
        return calendrierParis.date(from: comps)
    }

    /// Parse "YYYY-MM-DD HH:mm:ss" ou "YYYY-MM-DD HH:mm" en heure Europe/Paris.
    static func parseDateHeureSQL(_ raw: String) -> Date? {
        let parts = raw.split(separator: " ")
        guard parts.count == 2 else { return parseJourISO(raw) }
        let dateParts = parts[0].split(separator: "-")
        let timeParts = parts[1].split(separator: ":")
        guard dateParts.count == 3, timeParts.count >= 2,
              let y = Int(dateParts[0]), let m = Int(dateParts[1]), let d = Int(dateParts[2]),
              let h = Int(timeParts[0]), let min = Int(timeParts[1]) else {
            return nil
        }
        let sec = timeParts.count >= 3 ? (Int(timeParts[2]) ?? 0) : 0
        var comps = DateComponents()
        comps.calendar = calendrierParis
        comps.timeZone = parisTZ
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = h
        comps.minute = min
        comps.second = sec
        return calendrierParis.date(from: comps)
    }

    /// Parse "DD/MM/YYYY" en jour civil Europe/Paris (14:00 par défaut).
    static func parseDateFRSlash(_ raw: String, heure: Int = 14) -> Date? {
        let parts = raw.split(separator: "/")
        guard parts.count == 3,
              let d = Int(parts[0]), let m = Int(parts[1]), let y = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d), y >= 2000 else {
            return nil
        }
        var comps = DateComponents()
        comps.calendar = calendrierParis
        comps.timeZone = parisTZ
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = heure
        comps.minute = 0
        comps.second = 0
        return calendrierParis.date(from: comps)
    }

    private static let strategieDateTexteFR: Date.ParseStrategy = Date.ParseStrategy(
        format: "\(day: .defaultDigits) \(month: .abbreviated) \(year: .defaultDigits)",
        locale: localeFR,
        timeZone: parisTZ
    )

    /// Parse "dd MMM yyyy" en français (ex: "24 déc. 2026").
    static func parseDateTexteFR(_ raw: String, heure: Int = 14) -> Date? {
        guard let d = try? Date(raw, strategy: strategieDateTexteFR) else { return nil }
        return calendrierParis.date(bySettingHour: heure, minute: 0, second: 0, of: d) ?? d
    }

    /// Formate une distance en km selon la locale française sans NumberFormatter.
    static func formatKm(_ km: Double) -> String {
        let precision = km < 10 ? 1 : 0
        return km.formatted(
            .number
                .precision(.fractionLength(precision))
                .locale(localeFR)
        )
    }
}
