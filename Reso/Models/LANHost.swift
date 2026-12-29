import Foundation

// MARK: - LANHost
// Représente un hôte découvert sur le réseau local.

struct LANHost: Identifiable {
    // id: UUID() est uniquement pour Identifiable (SwiftUI) — l'égalité sémantique est basée sur ipAddress
    let id = UUID()
    let ipAddress: String
    var hostname: String?
    var macAddress: String?
    var responseTime: Double?       // millisecondes, nil si non joignable
    var isReachable: Bool
    var bonjourServices: [String]   // ex: ["_http._tcp", "_ssh._tcp"]
    let discoveredAt: Date

    // MARK: - Computed

    /// Nom affiché : hostname si disponible, sinon IP.
    var displayName: String {
        hostname ?? ipAddress
    }

    /// Temps de réponse formaté.
    var responseTimeDisplay: String {
        guard let ms = responseTime else { return Measure.absent }
        return Measure.text(ms, digits: 1, unit: "ms")
    }

    /// Adresse MAC formatée.
    var macDisplay: String {
        macAddress?.lowercased() ?? Measure.absent
    }

    /// Services Bonjour listés.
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

// MARK: - Mock data (pour previews)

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
