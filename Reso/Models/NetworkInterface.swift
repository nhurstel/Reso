import Foundation

// MARK: - NetworkInterface

struct NetworkInterface: Identifiable, Hashable {
    var id: String { bsdName }

    let bsdName: String             // "en0", "en1", "utun0"…
    let displayName: String         // "Wi-Fi", "Ethernet"…
    let type: InterfaceType

    var isActive: Bool              // has a valid IP address
    var ipv4Address: String?
    var subnetMask: String?
    var gateway: String?
    var macAddress: String?
    var dns: [String]
    var ssid: String?               // Wi-Fi only
    var ipv6Address: String?
    var isLinkActive = false        // cable plugged in or Wi-Fi associated, even without an IP address
    var hasDefaultRoute = false     // connected to the Internet: preselected, never shown separately
    var ipv4Method: IPv4Method?     // saved setting; nil if unknown
    var configuration: ServiceConfiguration?  // saved settings; nil without a network service

    // MARK: - IPv4Method

    enum IPv4Method: Hashable {
        case dhcp, manual, other
    }

    // MARK: - InterfaceType

    enum InterfaceType: Hashable {
        case wifi, ethernet, thunderbolt, vpn, loopback, other

        var label: String {
            switch self {
            case .wifi:        return "Wi-Fi"
            case .ethernet:    return "Ethernet"
            case .thunderbolt: return String(localized: "Thunderbolt Bridge")
            case .vpn:         return "VPN"
            case .loopback:    return String(localized: "Loopback")
            case .other:       return String(localized: "Other")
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
        ipv4Address ?? Measure.absent
    }

    var subnetDisplay: String {
        guard let mask = subnetMask, !mask.isEmpty else { return Measure.absent }
        return "\(mask) (/\(IPValidator.prefixLength(from: mask)))"
    }

    var dnsDisplay: String {
        dns.isEmpty ? Measure.absent : dns.joined(separator: ", ")
    }

    var summary: String {
        if let ip = ipv4Address { return ip }
        if isActive { return String(localized: "Active") }
        return String(localized: "Inactive")
    }
}

// MARK: - Mock data (for previews)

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
