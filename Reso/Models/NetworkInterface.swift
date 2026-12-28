import Foundation

// MARK: - NetworkInterface

struct NetworkInterface: Identifiable, Hashable {
    var id: String { bsdName }

    let bsdName: String             // "en0", "en1", "utun0"…
    let displayName: String         // "Wi-Fi", "Ethernet"…
    let type: InterfaceType

    var isActive: Bool              // a une adresse IP valide
    var ipv4Address: String?
    var subnetMask: String?
    var gateway: String?
    var macAddress: String?
    var dns: [String]
    var ssid: String?               // Wi-Fi seulement
    var ipv6Address: String?
    var isLinkActive = false        // câble branché ou Wi-Fi associé, même sans adresse IP
    var isPrimary = false           // porte la route par défaut
    var ipv4Method: IPv4Method?     // réglage enregistré ; nil si inconnu
    var configuredDNS: [String] = []  // serveurs saisis, hors DHCP

    // MARK: - IPv4Method

    enum IPv4Method: Hashable {
        case dhcp, manual, other
    }

    // MARK: - InterfaceType

    enum InterfaceType: String, Hashable {
        case wifi        = "Wi-Fi"
        case ethernet    = "Ethernet"
        case thunderbolt = "Pont Thunderbolt"
        case vpn         = "VPN"
        case loopback    = "Boucle locale"
        case other       = "Autre"

        var icon: String {
            switch self {
            case .wifi:        return "wifi"
            case .ethernet:    return "cable.connector"
            case .thunderbolt: return "bolt.horizontal"
            case .vpn:         return "lock.shield"
            case .loopback:    return "arrow.triangle.2.circlepath"
            case .other:       return "network"
            }
        }

        var sortOrder: Int {
            switch self {
            case .wifi:        return 0
            case .ethernet:    return 1
            case .thunderbolt: return 2
            case .vpn:         return 3
            case .loopback:    return 5
            case .other:       return 4
            }
        }
    }

    // MARK: - Computed

    var statusColor: String {
        isActive ? "green" : "gray"
    }

    var ipDisplay: String {
        ipv4Address ?? (isActive ? "DHCP" : "—")
    }

    var subnetDisplay: String {
        guard let mask = subnetMask, !mask.isEmpty else { return "—" }
        return "\(mask) (/\(IPValidator.prefixLength(from: mask)))"
    }

    var dnsDisplay: String {
        dns.isEmpty ? "—" : dns.joined(separator: ", ")
    }

    var summary: String {
        if let ip = ipv4Address { return ip }
        if isActive { return "Actif" }
        return "Inactif"
    }
}

// MARK: - Mock data (pour previews)

extension NetworkInterface {
    static let mockWifi = NetworkInterface(
        bsdName: "en0",
        displayName: "Wi-Fi",
        type: .wifi,
        isActive: true,
        ipv4Address: "192.168.1.42",
        subnetMask: "255.255.255.0",
        gateway: "192.168.1.1",
        macAddress: "a4:c3:f0:12:34:56",
        dns: ["1.1.1.1", "8.8.8.8"],
        ssid: "MonReseau"
    )

    static let mockEthernet = NetworkInterface(
        bsdName: "en1",
        displayName: "Ethernet",
        type: .ethernet,
        isActive: false,
        ipv4Address: nil,
        subnetMask: nil,
        gateway: nil,
        macAddress: "a4:c3:f0:12:34:57",
        dns: []
    )
}
