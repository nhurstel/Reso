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

    /// "0.5%", and "0,5 %" in French.
    static func percent(_ value: Double, locale: Locale = locale) -> String {
        String(format: "%.1f", locale: locale, value) + (isFrench(locale) ? "\u{A0}%" : "%")
    }

    /// "340 ms", "41 s", "5 min 07 s", "2 h 05 min".
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds), 0)
        let (hours, minutes) = (total / 3600, total / 60 % 60)
        if hours > 0 { return String(format: "%d\u{A0}h\u{A0}%02d\u{A0}min", hours, minutes) }
        if minutes > 0 { return String(format: "%d\u{A0}min\u{A0}%02d\u{A0}s", minutes, total % 60) }
        return "\(total)\u{A0}s"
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

// MARK: - MonitoringSample
// Data point for live network monitoring.

struct MonitoringSample: Identifiable {
    let id = UUID()
    let timestamp: Date
    let bytesIn: UInt64           // total since the start of the session
    let bytesOut: UInt64
    let throughputIn: Double      // bytes/sec
    let throughputOut: Double     // bytes/sec
    let latency: Double?          // ms (nil on timeout)
    let jitter: Double?           // ms (latency variation)
    let packetLoss: Double        // 0.0 to 1.0
    let dnsResolutionTime: Double? // ms
    /// False if nothing was received: no counter, no response, no incoming byte.
    var isReceived = true

    // MARK: - Formatting

    static func formatThroughput(_ bytesPerSec: Double) -> String {
        formatBytes(bytesPerSec) + "/s"
    }

    static func formatDataVolume(_ bytes: UInt64) -> String {
        formatBytes(Double(bytes))
    }

    /// Powers of 1,000, like the Finder.
    private static func formatBytes(_ bytes: Double) -> String {
        if bytes < 1e3 { return Measure.text(bytes, digits: 0, unit: String(localized: "B")) }
        if bytes < 1e6 { return Measure.text(bytes / 1e3, digits: 1, unit: String(localized: "kB")) }
        if bytes < 1e9 { return Measure.text(bytes / 1e6, digits: 1, unit: String(localized: "MB")) }
        return Measure.text(bytes / 1e9, digits: 2, unit: String(localized: "GB"))
    }

    static func formatLatency(_ ms: Double?) -> String {
        guard let ms else { return Measure.absent }
        return Measure.text(ms, digits: ms < 1 ? 2 : 1, unit: "ms")
    }
}

// MARK: - Aggregated statistics

struct MonitoringStats {
    let avgLatency: Double?
    let minLatency: Double?
    let maxLatency: Double?
    let avgJitter: Double?
    let avgThroughputIn: Double
    let avgThroughputOut: Double
    let peakThroughputIn: Double
    let peakThroughputOut: Double
    let totalBytesIn: UInt64
    let totalBytesOut: UInt64
    let packetLoss: Double
    let sampleCount: Int
    let duration: TimeInterval

    /// Network quality score, 0-100
    var qualityScore: Int {
        guard sampleCount > 0 else { return 0 }
        var score = 100.0

        // Latency (max -40 points)
        if let avg = avgLatency {
            if avg > 200 { score -= 40 }
            else if avg > 100 { score -= 30 }
            else if avg > 50 { score -= 15 }
            else if avg > 20 { score -= 5 }
        }

        // Jitter (max -25 points)
        if let j = avgJitter {
            if j > 50 { score -= 25 }
            else if j > 20 { score -= 15 }
            else if j > 10 { score -= 8 }
            else if j > 5 { score -= 3 }
        }

        // Packet loss (max -35 points)
        if packetLoss > 0.1 { score -= 35 }
        else if packetLoss > 0.05 { score -= 25 }
        else if packetLoss > 0.02 { score -= 15 }
        else if packetLoss > 0.005 { score -= 5 }

        return max(0, Int(score))
    }

    /// Volume exchanged over the window; 0 if the counter went backwards.
    private static func volume(_ samples: [MonitoringSample], _ bytes: KeyPath<MonitoringSample, UInt64>) -> UInt64 {
        guard let first = samples.first?[keyPath: bytes], let last = samples.last?[keyPath: bytes],
              last > first else { return 0 }
        return last - first
    }

    static func compute(from samples: [MonitoringSample]) -> MonitoringStats {
        let latencies = samples.compactMap(\.latency)
        let jitters = samples.compactMap(\.jitter)
        // Without reception, zero throughput means missing data: it does not count in the average.
        let received = samples.filter(\.isReceived)

        return MonitoringStats(
            avgLatency: latencies.isEmpty ? nil : latencies.reduce(0, +) / Double(latencies.count),
            minLatency: latencies.min(),
            maxLatency: latencies.max(),
            avgJitter: jitters.isEmpty ? nil : jitters.reduce(0, +) / Double(jitters.count),
            avgThroughputIn: received.isEmpty ? 0 : received.map(\.throughputIn).reduce(0, +) / Double(received.count),
            avgThroughputOut: received.isEmpty ? 0 : received.map(\.throughputOut).reduce(0, +) / Double(received.count),
            peakThroughputIn: samples.map(\.throughputIn).max() ?? 0,
            peakThroughputOut: samples.map(\.throughputOut).max() ?? 0,
            totalBytesIn: volume(samples, \.bytesIn),
            totalBytesOut: volume(samples, \.bytesOut),
            packetLoss: samples.isEmpty ? 0 : Double(samples.filter { $0.latency == nil }.count) / Double(samples.count),
            sampleCount: samples.count,
            duration: {
                guard let first = samples.first, let last = samples.last else { return 0 }
                return last.timestamp.timeIntervalSince(first.timestamp)
            }()
        )
    }
}
