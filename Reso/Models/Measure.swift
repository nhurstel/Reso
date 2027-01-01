import Foundation

// MARK: - Measure

/// Number and date formats, in the language of the app and with the regional settings of the Mac.
enum Measure {
    /// Missing value. Never zero.
    static let absent = "–"

    /// `Locale.current` follows macOS: on a German Mac, it would put German month names in an English app.
    static let locale = locale(language: Bundle.main.preferredLocalizations.first ?? "en", system: .current)

    static func locale(language: String, system: Locale) -> Locale {
        if system.language.languageCode?.identifier == language { return system }
        return Locale(identifier: [language, system.region?.identifier].compactMap { $0 }.joined(separator: "_"))
    }

    static func text(_ value: Double, digits: Int, unit: String) -> String {
        String(format: "%.\(digits)f", locale: locale, value) + "\u{A0}" + unit
    }

    // MARK: Dates

    /// "2:02 PM". In French, the style guide asks for "14 h 02".
    static func time(_ date: Date, locale: Locale = locale) -> String {
        isFrench(locale) ? format(date, locale) { $0.dateFormat = "H'\u{A0}h\u{A0}'mm" }
                         : format(date, locale) { $0.timeStyle = .short }
    }

    /// "December 29, 2026"
    static func day(_ date: Date, locale: Locale = locale) -> String {
        guard isFrench(locale) else { return format(date, locale) { $0.dateStyle = .long } }
        let day = Calendar(identifier: .gregorian).component(.day, from: date)
        return format(date, locale) { $0.dateFormat = (day == 1 ? "d'er" : "d'") + "\u{A0}'MMMM'\u{A0}'yyyy" }
    }

    /// "December 29, 2026 at 2:02 PM"
    static func dayAndTime(_ date: Date, locale: Locale = locale) -> String {
        isFrench(locale) ? "\(day(date, locale: locale)), \(time(date, locale: locale))"
                         : format(date, locale) { $0.dateStyle = .long; $0.timeStyle = .short }
    }

    /// "2:02:07 PM", in a table.
    static func tableTime(_ date: Date, locale: Locale = locale) -> String {
        format(date, locale) { $0.timeStyle = .medium }
    }

    /// "12/29/2026, 2:02 PM", in a table.
    static func tableDate(_ date: Date, locale: Locale = locale) -> String {
        format(date, locale) { $0.setLocalizedDateFormatFromTemplate("yyyyMMddjjmm") }
    }

    /// "2026-12-29T14:02:07+01:00", in a file or a log.
    static func fileTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    /// "2026-12-29", at the start of a file name.
    static func fileDate(_ date: Date) -> String {
        format(date, Locale(identifier: "en_US_POSIX")) { $0.dateFormat = "yyyy-MM-dd" }
    }

    private static func isFrench(_ locale: Locale) -> Bool {
        locale.language.languageCode?.identifier == "fr"
    }

    private static func format(_ date: Date, _ locale: Locale, _ style: (DateFormatter) -> Void) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        style(formatter)
        return formatter.string(from: date)
    }
}
