import Foundation

// MARK: - TracerouteHop
// A hop in a traceroute.

struct TracerouteHop: Identifiable {
    let id = UUID()
    let number: Int
    var hostname: String?
    var ip: String?
    var latencies: [Double] = []  // en ms

    var isTimeout: Bool { latencies.isEmpty && ip == nil }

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
        guard let avg = averageLatency else { return Measure.absent }
        return Measure.text(avg, digits: 1, unit: "ms")
    }
}

// MARK: - TracerouteParser

/// Rebuilds the hops from the lines of `traceroute`.
struct TracerouteParser {
    private(set) var hops: [TracerouteHop] = []

    /// Formats:
    /// - ` 1  box (192.168.1.1)  1.2 ms  1.4 ms  1.7 ms`
    /// - ` 2  * * *`
    /// - `    other (10.0.0.2)  4.0 ms`: continues the previous hop, through another router
    mutating func consume(_ line: String) {
        var parts = line.split(separator: " ").map(String.init)
        guard let first = parts.first, !first.hasPrefix("traceroute") else { return }
        if let number = Int(first) {
            hops.append(TracerouteHop(number: number))
            parts.removeFirst()
        }
        guard let index = hops.indices.last else { return }

        for (position, part) in parts.enumerated() {
            if part == "ms" {
                if position > 0, let latency = Double(parts[position - 1]) { hops[index].latencies.append(latency) }
            } else if part.hasPrefix("("), part.hasSuffix(")") {
                if hops[index].ip == nil { hops[index].ip = String(part.dropFirst().dropLast()) }
            } else if part != "*", !part.hasPrefix("!"), Double(part) == nil, hops[index].hostname == nil {
                hops[index].hostname = part
            }
        }
    }
}
