import Foundation

// MARK: - Measure

/// Formats de la charte : virgule décimale, espaces insécables, quelle que soit la langue du Mac.
enum Measure {
    /// Valeur absente. Jamais zéro.
    static let absent = "–"

    private static let locale = Locale(identifier: "fr_FR")

    static func text(_ value: Double, digits: Int, unit: String) -> String {
        String(format: "%.\(digits)f", locale: locale, value) + "\u{A0}" + unit
    }

    /// « 340 ms », « 41 s », « 5 min 07 s », « 2 h 05 min ».
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds), 0)
        let (hours, minutes) = (total / 3600, total / 60 % 60)
        if hours > 0 { return String(format: "%d\u{A0}h\u{A0}%02d\u{A0}min", hours, minutes) }
        if minutes > 0 { return String(format: "%d\u{A0}min\u{A0}%02d\u{A0}s", minutes, total % 60) }
        return "\(total)\u{A0}s"
    }

    // MARK: Dates

    /// « 14 h 02 »
    static func time(_ date: Date) -> String { format(date, "H'\u{A0}h\u{A0}'mm") }

    /// « 29 décembre 2026 »
    static func day(_ date: Date) -> String { format(date, "d'\u{A0}'MMMM'\u{A0}'yyyy") }

    /// « 29 décembre 2026, 14 h 02 »
    static func dayAndTime(_ date: Date) -> String { "\(day(date)), \(time(date))" }

    /// « 14:02:07 », dans un tableau.
    static func tableTime(_ date: Date) -> String { format(date, "HH:mm:ss") }

    /// « 29/12/2026 14:02 », dans un tableau.
    static func tableDate(_ date: Date) -> String { format(date, "dd/MM/yyyy'\u{A0}'HH:mm") }

    /// « 2026-12-29T14:02:07+01:00 », dans un fichier ou un journal.
    static func fileTimestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    /// « 2026-12-29 », en tête d'un nom de fichier.
    static func fileDate(_ date: Date) -> String { format(date, "yyyy-MM-dd") }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

// MARK: - MonitoringSample
// Point de données pour le monitoring réseau temps réel.

struct MonitoringSample: Identifiable {
    let id = UUID()
    let timestamp: Date
    let bytesIn: UInt64           // cumul depuis le début de la session
    let bytesOut: UInt64
    let throughputIn: Double      // bytes/sec
    let throughputOut: Double     // bytes/sec
    let latency: Double?          // ms (nil si timeout)
    let jitter: Double?           // ms (variation de latence)
    let packetLoss: Double        // 0.0 à 1.0
    let dnsResolutionTime: Double? // ms
    /// Faux si rien n'a été reçu : ni compteur, ni réponse, ni octet entrant.
    var isReceived = true

    // MARK: - Formatage

    static func formatThroughput(_ bytesPerSec: Double) -> String {
        formatBytes(bytesPerSec) + "/s"
    }

    static func formatDataVolume(_ bytes: UInt64) -> String {
        formatBytes(Double(bytes))
    }

    /// Puissances de 1 000, comme le Finder et les unités Mo et Go.
    private static func formatBytes(_ bytes: Double) -> String {
        if bytes < 1e3 { return Measure.text(bytes, digits: 0, unit: "o") }
        if bytes < 1e6 { return Measure.text(bytes / 1e3, digits: 1, unit: "ko") }
        if bytes < 1e9 { return Measure.text(bytes / 1e6, digits: 1, unit: "Mo") }
        return Measure.text(bytes / 1e9, digits: 2, unit: "Go")
    }

    static func formatLatency(_ ms: Double?) -> String {
        guard let ms else { return Measure.absent }
        return Measure.text(ms, digits: ms < 1 ? 2 : 1, unit: "ms")
    }
}

// MARK: - Statistiques agrégées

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

    /// Score de qualité réseau 0-100
    var qualityScore: Int {
        guard sampleCount > 0 else { return 0 }
        var score = 100.0

        // Latence (max -40 points)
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

    /// Volume échangé sur la fenêtre ; 0 si le compteur a reculé.
    private static func volume(_ samples: [MonitoringSample], _ bytes: KeyPath<MonitoringSample, UInt64>) -> UInt64 {
        guard let first = samples.first?[keyPath: bytes], let last = samples.last?[keyPath: bytes],
              last > first else { return 0 }
        return last - first
    }

    static func compute(from samples: [MonitoringSample]) -> MonitoringStats {
        let latencies = samples.compactMap(\.latency)
        let jitters = samples.compactMap(\.jitter)
        // Sans réception, un débit nul est une absence de donnée : il ne compte pas dans la moyenne.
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
