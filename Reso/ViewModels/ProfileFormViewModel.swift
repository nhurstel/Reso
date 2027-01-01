import Foundation

// MARK: - ProfileFormViewModel

@MainActor
final class ProfileFormViewModel: ObservableObject {

    // MARK: - Form fields
    @Published var name: String = ""
    @Published var groupName: String = ""
    @Published var notes: String = ""
    @Published var selectedInterfaceName: String = ""
    @Published var selectedInterfaceDisplayName: String = ""

    @Published var ipMode: NetworkProfile.IPMode = .dhcp
    @Published var ipAddress: String = ""
    @Published var subnetMask: String = "255.255.255.0"
    @Published var gateway: String = ""
    /// One field per server, IPv4 or IPv6; empty fields are ignored.
    @Published var dnsServers: [String] = ["", ""]
    @Published var searchDomains: String = ""
    @Published var ipv6Mode: NetworkProfile.IPv6Mode = .automatic
    @Published var ipv6Address: String = ""
    @Published var ipv6PrefixLength: String = "64"
    @Published var icon: String = "network"
    @Published var color: String = "blue"

    // Proxy
    @Published var proxyEnabled: Bool = false
    @Published var proxyHTTPHost: String = ""
    @Published var proxyHTTPPort: String = ""
    @Published var proxyHTTPSHost: String = ""
    @Published var proxyHTTPSPort: String = ""
    @Published var proxyHTTPSReusesHTTP: Bool = true
    @Published var proxySOCKSHost: String = ""
    @Published var proxySOCKSPort: String = ""
    @Published var proxyPACURL: String = ""
    @Published var proxyBypassDomains: String = ""

    // AutoSwitch
    @Published var isAutoSwitchEnabled: Bool = false
    @Published var autoSwitchSSIDsText: String = ""
    /// 0 = first, 100 = last.
    @Published var autoSwitchPriority: Int = 50

    /// Edited profile: starting point of `buildProfile()`, so as not to lose anything
    /// the form does not show (favorite, creation date…).
    private let original: NetworkProfile?
    var existingId: UUID? { original?.id }

    // MARK: - Init

    /// - Parameter group: group suggested for a new profile.
    init(editing profile: NetworkProfile? = nil, group: String = "") {
        original = profile
        groupName = group
        if let profile { populate(from: profile) }
    }

    // MARK: - Validation
    // Computed at each read: no delay during which a wrong value would pass.

    /// What prevents saving. Same rules as applying the profile.
    var problems: [String] {
        var problems: [String] = []
        if name.trimmed.isEmpty { problems.append(String(localized: "Name required")) }
        if selectedInterfaceName.isEmpty { problems.append(String(localized: "Interface required")) }
        return problems + ProfileValidator.problems(in: buildProfile())
    }

    var isValid: Bool { problems.isEmpty }

    // Errors under the fields: only after typing, an empty field is not "wrong".

    var ipError: String? {
        error(String(localized: "Invalid IP address. Enter four values from 0 to 255."), ipAddress, when: ipMode == .staticIP, IPValidator.isValidIPv4)
    }
    var maskError: String? {
        error(String(localized: "Invalid subnet mask. Example: 255.255.255.0."), subnetMask, when: ipMode == .staticIP, IPValidator.isValidSubnetMask)
    }
    var gatewayError: String? {
        error(String(localized: "Invalid gateway. Enter four values from 0 to 255."), gateway, when: ipMode == .staticIP, IPValidator.isValidIPv4)
    }
    func dnsError(at index: Int) -> String? {
        guard dnsServers.indices.contains(index) else { return nil }
        return error(String(localized: "Invalid address. Enter an IPv4 or IPv6 address."), dnsServers[index], IPValidator.isValidIP)
    }
    var ipv6Error: String? {
        error(String(localized: "Invalid IPv6 address. Example: 2001:db8::1."), ipv6Address, when: ipv6Mode == .manual, IPValidator.isValidIPv6)
    }
    var ipv6PrefixError: String? {
        error(String(localized: "Invalid prefix. Enter a value from 1 to 128."), ipv6PrefixLength, when: ipv6Mode == .manual, IPValidator.isValidPrefixLength)
    }
    var proxyHTTPPortError: String? {
        error(Self.portMessage, proxyHTTPPort, when: proxyEnabled, IPValidator.isValidPort)
    }
    var proxyHTTPSPortError: String? {
        error(Self.portMessage, proxyHTTPSPort, when: proxyEnabled && !proxyHTTPSReusesHTTP, IPValidator.isValidPort)
    }
    var proxySOCKSPortError: String? {
        error(Self.portMessage, proxySOCKSPort, when: proxyEnabled, IPValidator.isValidPort)
    }

    private static let portMessage = String(localized: "Invalid port. Enter a value from 1 to 65535.")

    private func error(
        _ message: String, _ value: String, when applies: Bool = true, _ isValid: (String) -> Bool
    ) -> String? {
        let value = value.trimmed
        return !applies || value.isEmpty || isValid(value) ? nil : message
    }

    // MARK: - DNS servers

    var dns1: String {
        get { dnsServers.first ?? "" }
        set { setDNS(newValue, at: 0) }
    }
    var dns2: String {
        get { dnsServers.count > 1 ? dnsServers[1] : "" }
        set { setDNS(newValue, at: 1) }
    }

    func setDNS(_ value: String, at index: Int) {
        while dnsServers.count <= index { dnsServers.append("") }
        dnsServers[index] = value
    }

    func addDNSServer() { dnsServers.append("") }

    func removeDNSServer(at index: Int) {
        guard dnsServers.indices.contains(index) else { return }
        dnsServers.remove(at: index)
    }

    /// Always at least two visible fields.
    private func showDNS(_ servers: [String]) {
        dnsServers = servers + Array(repeating: "", count: max(0, 2 - servers.count))
    }

    // MARK: - Computed

    var hasInterface: Bool { !selectedInterfaceName.isEmpty }

    var commonMasks: [String] {
        ["/8  → 255.0.0.0", "/16 → 255.255.0.0", "/24 → 255.255.255.0",
         "/25 → 255.255.255.128", "/26 → 255.255.255.192", "/28 → 255.255.255.240",
         "/30 → 255.255.255.252"]
    }

    // MARK: - Build profile

    func buildProfile() -> NetworkProfile {
        var p = original ?? NetworkProfile(name: "", interfaceName: "", interfaceDisplayName: "")
        p.name = name.trimmed
        p.interfaceName = selectedInterfaceName
        p.interfaceDisplayName = selectedInterfaceDisplayName
        p.icon = icon
        p.color = color
        p.groupName = groupName.trimmed
        p.notes = notes
        p.ipMode = ipMode
        p.ipAddress = ipAddress.trimmed
        p.subnetMask = subnetMask.trimmed
        p.gateway = gateway.trimmed
        p.dnsServers = dnsServers.map(\.trimmed).filter { !$0.isEmpty }
        p.searchDomains = searchDomains.commaSeparated
        p.ipv6Mode = ipv6Mode
        p.ipv6Address = ipv6Address.trimmed
        p.ipv6PrefixLength = ipv6PrefixLength.trimmed

        p.proxy = ProxyConfig(
            isEnabled: proxyEnabled,
            httpHost: proxyHTTPHost.trimmed,
            httpPort: proxyHTTPPort.trimmed,
            httpsHost: proxyHTTPSHost.trimmed,
            httpsPort: proxyHTTPSPort.trimmed,
            httpsReusesHTTP: proxyHTTPSReusesHTTP,
            socksHost: proxySOCKSHost.trimmed,
            socksPort: proxySOCKSPort.trimmed,
            pacURL: proxyPACURL.trimmed,
            bypassDomains: proxyBypassDomains.trimmed
        )

        p.isAutoSwitchEnabled = isAutoSwitchEnabled
        p.autoSwitchSSIDs = autoSwitchSSIDsText.commaSeparated
        p.autoSwitchPriority = autoSwitchPriority
        p.updatedAt = Date()
        return p
    }

    func populate(from interface: NetworkInterface) {
        selectedInterfaceName = interface.bsdName
        selectedInterfaceDisplayName = interface.displayName
        // DHCP interface: copying its lease would turn it into a fixed address.
        let isDHCP = interface.ipv4Method == .dhcp
        if isDHCP {
            ipMode = .dhcp
        } else if let ip = interface.ipv4Address, !ip.isEmpty {
            ipMode = .staticIP
            ipAddress = ip
            subnetMask = interface.subnetMask ?? "255.255.255.0"
            gateway = interface.gateway ?? ""
        }
        let servers = isDHCP ? interface.configuredDNS : interface.dns
        if !servers.isEmpty { showDNS(servers) }
    }

    func applyDNSPreset(_ preset: DNSPreset) { showDNS(preset.servers) }

    func applyMaskFromCIDR(_ cidr: Int) {
        subnetMask = Self.cidrToMask(cidr)
    }

    // MARK: - Private

    private func populate(from p: NetworkProfile) {
        name = p.name
        groupName = p.groupName
        notes = p.notes
        selectedInterfaceName = p.interfaceName
        selectedInterfaceDisplayName = p.interfaceDisplayName
        ipMode = p.ipMode
        ipAddress = p.ipAddress
        subnetMask = p.subnetMask
        gateway = p.gateway
        showDNS(p.dnsServers)
        searchDomains = p.searchDomains.joined(separator: ", ")
        ipv6Mode = p.ipv6Mode
        ipv6Address = p.ipv6Address
        ipv6PrefixLength = p.ipv6PrefixLength
        icon = p.icon
        color = p.color

        proxyEnabled = p.proxy.isEnabled
        proxyHTTPHost = p.proxy.httpHost
        proxyHTTPPort = p.proxy.httpPort
        proxyHTTPSHost = p.proxy.httpsHost
        proxyHTTPSPort = p.proxy.httpsPort
        proxyHTTPSReusesHTTP = p.proxy.httpsReusesHTTP
        proxySOCKSHost = p.proxy.socksHost
        proxySOCKSPort = p.proxy.socksPort
        proxyPACURL = p.proxy.pacURL
        proxyBypassDomains = p.proxy.bypassDomains

        isAutoSwitchEnabled = p.isAutoSwitchEnabled
        autoSwitchSSIDsText = p.autoSwitchSSIDs.joined(separator: ", ")
        autoSwitchPriority = p.autoSwitchPriority
    }

    nonisolated static func cidrToMask(_ prefix: Int) -> String {
        let bits = prefix >= 32 ? UInt32.max : prefix > 0 ? ~(UInt32.max >> prefix) : 0
        return [bits >> 24, (bits >> 16) & 0xFF, (bits >> 8) & 0xFF, bits & 0xFF]
            .map { "\($0)" }.joined(separator: ".")
    }
}
