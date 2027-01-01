import Foundation

// MARK: - NetworkProfile

struct NetworkProfile: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var icon: String = "network"
    var color: String = "blue"
    var groupName: String = ""
    var notes: String = ""

    // Target interface
    var interfaceName: String           // BSD name, e.g. "en0"
    var interfaceDisplayName: String    // ex: "Wi-Fi"

    // IPv4
    var ipMode: IPMode = .dhcp
    var ipAddress: String = ""
    var subnetMask: String = "255.255.255.0"
    var gateway: String = ""

    // DNS
    var dnsServers: [String] = []
    var searchDomains: [String] = []

    // IPv6
    var ipv6Mode: IPv6Mode = .automatic
    var ipv6Address: String = ""
    var ipv6PrefixLength: String = "64"

    // Proxy
    var proxy: ProxyConfig = .none

    // AutoSwitch
    var autoSwitchSSIDs: [String] = []
    var isAutoSwitchEnabled: Bool = false
    var autoSwitchPriority: Int = 50   // 0 = highest priority, 100 = lowest. 50 by default.

    // Metadata
    var isFavorite: Bool = false
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    // MARK: - Enums
    // The raw values are stored in profiles and exported files: never translate them.

    enum IPMode: String, Codable, CaseIterable {
        case dhcp      = "DHCP"
        case staticIP  = "Manuel"

        var label: String { self == .dhcp ? "DHCP" : String(localized: "Manual") }
    }

    enum IPv6Mode: String, Codable, CaseIterable {
        case automatic = "Automatique"
        case disabled  = "Désactivé"
        case manual    = "Manuel"

        var label: String {
            switch self {
            case .automatic: return String(localized: "Automatic")
            case .disabled:  return String(localized: "Off")
            case .manual:    return String(localized: "Manual")
            }
        }
    }

    // MARK: - Computed

    var summary: String {
        switch ipMode {
        case .dhcp:     return "DHCP"
        case .staticIP: return ipAddress.isEmpty ? ipMode.label : ipAddress
        }
    }

    var dnsDisplay: String {
        dnsServers.isEmpty ? Measure.absent : dnsServers.joined(separator: ", ")
    }

    var profileColor: ProfileColor {
        ProfileColor(rawValue: color) ?? .blue
    }

    var autoSwitchDisplay: String {
        guard isAutoSwitchEnabled, !autoSwitchSSIDs.isEmpty else { return String(localized: "Inactive") }
        return autoSwitchSSIDs.joined(separator: ", ")
    }

    var isValid: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return !interfaceName.isEmpty && ProfileValidator.problems(in: self).isEmpty
    }

    var proxyDisplay: String {
        guard proxy.isEnabled else { return String(localized: "Inactive") }
        var parts: [String] = []
        if proxy.hasHTTP { parts.append("HTTP") }
        if proxy.hasHTTPS { parts.append("HTTPS") }
        if proxy.hasSOCKS { parts.append("SOCKS") }
        if proxy.hasPAC { parts.append("PAC") }
        return parts.isEmpty ? String(localized: "Enabled") : parts.joined(separator: ", ")
    }
}

// MARK: - Codable (backward compat: old profiles have no autoSwitch* keys)

extension NetworkProfile {
    enum CodingKeys: String, CodingKey {
        case id, name, icon, color, groupName, notes
        case interfaceName, interfaceDisplayName
        case ipMode, ipAddress, subnetMask, gateway
        case dnsServers, searchDomains
        case ipv6Mode, ipv6Address, ipv6PrefixLength
        case proxy
        case autoSwitchSSIDs, isAutoSwitchEnabled, autoSwitchPriority
        case isFavorite, createdAt, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        icon = try c.decodeIfPresent(String.self, forKey: .icon) ?? "network"
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "blue"
        groupName = try c.decodeIfPresent(String.self, forKey: .groupName) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        interfaceName = try c.decode(String.self, forKey: .interfaceName)
        interfaceDisplayName = try c.decode(String.self, forKey: .interfaceDisplayName)
        ipMode = try c.decodeIfPresent(IPMode.self, forKey: .ipMode) ?? .dhcp
        ipAddress = try c.decodeIfPresent(String.self, forKey: .ipAddress) ?? ""
        subnetMask = try c.decodeIfPresent(String.self, forKey: .subnetMask) ?? "255.255.255.0"
        gateway = try c.decodeIfPresent(String.self, forKey: .gateway) ?? ""
        dnsServers = try c.decodeIfPresent([String].self, forKey: .dnsServers) ?? []
        searchDomains = try c.decodeIfPresent([String].self, forKey: .searchDomains) ?? []
        ipv6Mode = try c.decodeIfPresent(IPv6Mode.self, forKey: .ipv6Mode) ?? .automatic
        ipv6Address = try c.decodeIfPresent(String.self, forKey: .ipv6Address) ?? ""
        ipv6PrefixLength = try c.decodeIfPresent(String.self, forKey: .ipv6PrefixLength) ?? "64"
        proxy = try c.decodeIfPresent(ProxyConfig.self, forKey: .proxy) ?? .none
        autoSwitchSSIDs = try c.decodeIfPresent([String].self, forKey: .autoSwitchSSIDs) ?? []
        isAutoSwitchEnabled = try c.decodeIfPresent(Bool.self, forKey: .isAutoSwitchEnabled) ?? false
        autoSwitchPriority = try c.decodeIfPresent(Int.self, forKey: .autoSwitchPriority) ?? 50
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }
}

// MARK: - Snapshot

extension NetworkProfile {
    /// Creates a profile from the currently active network interface
    static func snapshot(from interface: NetworkInterface, named name: String) -> NetworkProfile {
        var profile = NetworkProfile(
            name: name,
            interfaceName: interface.bsdName,
            interfaceDisplayName: interface.displayName
        )
        // DHCP interface: freezing its lease would create an address conflict later.
        let isDHCP = interface.ipv4Method == .dhcp
        if !isDHCP, let ip = interface.ipv4Address, !ip.isEmpty {
            profile.ipMode = .staticIP
            profile.ipAddress = ip
            profile.subnetMask = interface.subnetMask ?? "255.255.255.0"
            profile.gateway = interface.gateway ?? ""
        } else {
            profile.ipMode = .dhcp
        }
        profile.dnsServers = isDHCP ? interface.configuredDNS : interface.dns
        return profile
    }
}

// MARK: - Known DNS Presets

struct DNSPreset: Identifiable {
    let id = UUID()
    let name: String
    let servers: [String]

    static let all: [DNSPreset] = [
        .init(name: "Cloudflare", servers: ["1.1.1.1", "1.0.0.1"]),
        .init(name: "Google", servers: ["8.8.8.8", "8.8.4.4"]),
        .init(name: "Quad9", servers: ["9.9.9.9", "149.112.112.112"]),
        .init(name: "OpenDNS", servers: ["208.67.222.222", "208.67.220.220"]),
        .init(name: "AdGuard", servers: ["94.140.14.14", "94.140.15.15"]),
        .init(name: "FDN", servers: ["80.67.169.40", "80.67.169.12"]),
    ]
}

// MARK: - ProxyConfig

struct ProxyConfig: Codable, Hashable {
    var isEnabled: Bool = false

    // HTTP
    var httpHost: String = ""
    var httpPort: String = ""

    // HTTPS
    var httpsHost: String = ""
    var httpsPort: String = ""
    var httpsReusesHTTP: Bool = true

    // SOCKS
    var socksHost: String = ""
    var socksPort: String = ""

    // PAC
    var pacURL: String = ""

    // Bypass
    var bypassDomains: String = ""

    static let none = ProxyConfig()

    // MARK: - Computed

    var effectiveHTTPSHost: String { httpsReusesHTTP ? httpHost : httpsHost }
    var effectiveHTTPSPort: String { httpsReusesHTTP ? httpPort : httpsPort }

    var hasHTTP: Bool { !httpHost.trimmingCharacters(in: .whitespaces).isEmpty }
    var hasHTTPS: Bool { !effectiveHTTPSHost.trimmingCharacters(in: .whitespaces).isEmpty }
    var hasSOCKS: Bool { !socksHost.trimmingCharacters(in: .whitespaces).isEmpty }
    var hasPAC: Bool { !pacURL.trimmingCharacters(in: .whitespaces).isEmpty }
    var hasBypass: Bool { !bypassList.isEmpty }

    var bypassList: [String] { bypassDomains.commaSeparated }
}
