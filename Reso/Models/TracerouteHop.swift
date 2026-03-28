import Foundation

// MARK: - TracerouteHop
// Représente un saut (hop) dans un traceroute.

struct TracerouteHop: Identifiable {
    let id = UUID()
    let number: Int
    let hostname: String?
    let ip: String?
    let latencies: [Double]  // en ms
    let isTimeout: Bool

    var averageLatency: Double? {
        guard !latencies.isEmpty else { return nil }
        return latencies.reduce(0, +) / Double(latencies.count)
    }

    var displayName: String {
        if let hostname, let ip {
            return "\(hostname) (\(ip))"
        } else if let ip {
            return ip
        } else if let hostname {
            return hostname
        }
        return "* * *"
    }

    var latencyDisplay: String {
        guard let avg = averageLatency else { return "—" }
        return String(format: "%.1f ms", avg)
    }
}
