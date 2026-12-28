import Foundation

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

    // MARK: - Formatage

    static func formatThroughput(_ bytesPerSec: Double) -> String {
        if bytesPerSec < 1024 {
            return String(format: "%.0f B/s", bytesPerSec)
        } else if bytesPerSec < 1024 * 1024 {
            return String(format: "%.1f KB/s", bytesPerSec / 1024)
        } else if bytesPerSec < 1024 * 1024 * 1024 {
            return String(format: "%.1f MB/s", bytesPerSec / (1024 * 1024))
        } else {
            return String(format: "%.2f GB/s", bytesPerSec / (1024 * 1024 * 1024))
        }
    }

    static func formatDataVolume(_ bytes: UInt64) -> String {
        let b = Double(bytes)
        if b < 1024 {
            return String(format: "%.0f B", b)
        } else if b < 1024 * 1024 {
            return String(format: "%.1f KB", b / 1024)
        } else if b < 1024 * 1024 * 1024 {
            return String(format: "%.1f MB", b / (1024 * 1024))
        } else {
            return String(format: "%.2f GB", b / (1024 * 1024 * 1024))
        }
    }

    static func formatLatency(_ ms: Double?) -> String {
        guard let ms else { return "—" }
        if ms < 1 {
            return String(format: "%.2f ms", ms)
        }
        return String(format: "%.1f ms", ms)
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let h = Int(seconds) / 3600
        let m = (Int(seconds) % 3600) / 60
        let s = Int(seconds) % 60
        if h > 0 {
            return String(format: "%dh %02dm %02ds", h, m, s)
        } else if m > 0 {
            return String(format: "%dm %02ds", m, s)
        }
        return String(format: "%ds", s)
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

    var qualityLabel: String {
        switch qualityScore {
        case 90...100: return "Excellent"
        case 70..<90:  return "Bon"
        case 50..<70:  return "Moyen"
        case 30..<50:  return "Dégradé"
        default:       return "Mauvais"
        }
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

        return MonitoringStats(
            avgLatency: latencies.isEmpty ? nil : latencies.reduce(0, +) / Double(latencies.count),
            minLatency: latencies.min(),
            maxLatency: latencies.max(),
            avgJitter: jitters.isEmpty ? nil : jitters.reduce(0, +) / Double(jitters.count),
            avgThroughputIn: samples.isEmpty ? 0 : samples.map(\.throughputIn).reduce(0, +) / Double(samples.count),
            avgThroughputOut: samples.isEmpty ? 0 : samples.map(\.throughputOut).reduce(0, +) / Double(samples.count),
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

// MARK: - Qualité réseau enum

enum NetworkQuality: String, CaseIterable {
    case excellent = "Excellent"
    case good = "Bon"
    case fair = "Moyen"
    case degraded = "Dégradé"
    case poor = "Mauvais"

    init(score: Int) {
        switch score {
        case 90...100: self = .excellent
        case 70..<90:  self = .good
        case 50..<70:  self = .fair
        case 30..<50:  self = .degraded
        default:       self = .poor
        }
    }
}
