import Foundation

// MARK: - LANHost
// A host discovered on the local network.

struct LANHost: Identifiable {
    // id: UUID() is only for Identifiable (SwiftUI); semantic equality is based on ipAddress
    let id = UUID()
    let ipAddress: String
    var hostname: String?
    var macAddress: String?
    var responseTime: Double?       // milliseconds, nil if unreachable
    var isReachable: Bool
    var bonjourServices: [String]   // e.g. ["_http._tcp", "_ssh._tcp"]
    let discoveredAt: Date

    // MARK: - Computed

    /// Displayed name: host name if available, otherwise the IP address.
    var displayName: String {
        hostname ?? ipAddress
    }

    /// Formatted response time.
    var responseTimeDisplay: String {
        guard let ms = responseTime else { return Measure.absent }
        return Measure.text(ms, digits: 1, unit: "ms")
    }

    /// Formatted MAC address.
    var macDisplay: String {
        macAddress?.lowercased() ?? Measure.absent
    }

    /// Listed Bonjour services.
    var servicesDisplay: String {
        bonjourServices.isEmpty ? Measure.absent : bonjourServices.joined(separator: ", ")
    }
}

// MARK: - Hashable / Equatable

extension LANHost: Hashable {
    static func == (lhs: LANHost, rhs: LANHost) -> Bool {
        lhs.ipAddress == rhs.ipAddress
    }
    func hash(into hasher: inout Hasher) {
        hasher.combine(ipAddress)
    }
}

// MARK: - Mock data (for previews)

extension LANHost {
    static let mockReachable = LANHost(
        ipAddress: "192.168.1.1",
        hostname: "gateway.local",
        macAddress: "aa:bb:cc:dd:ee:ff",
        responseTime: 1.2,
        isReachable: true,
        bonjourServices: ["_http._tcp"],
        discoveredAt: Date()
    )

    static let mockUnreachable = LANHost(
        ipAddress: "192.168.1.50",
        hostname: nil,
        macAddress: nil,
        responseTime: nil,
        isReachable: false,
        bonjourServices: [],
        discoveredAt: Date()
    )

    static let mockSamples: [LANHost] = [
        .mockReachable,
        LANHost(ipAddress: "192.168.1.10", hostname: "macbook.local",
                macAddress: "11:22:33:44:55:66", responseTime: 0.5,
                isReachable: true, bonjourServices: ["_ssh._tcp", "_smb._tcp"],
                discoveredAt: Date()),
        LANHost(ipAddress: "192.168.1.20", hostname: "printer.local",
                macAddress: "ab:cd:ef:01:23:45", responseTime: 3.8,
                isReachable: true, bonjourServices: ["_ipp._tcp", "_printer._tcp"],
                discoveredAt: Date()),
        LANHost(ipAddress: "192.168.1.30", hostname: nil,
                macAddress: "de:ad:be:ef:ca:fe", responseTime: 12.4,
                isReachable: true, bonjourServices: [],
                discoveredAt: Date()),
    ]
}
