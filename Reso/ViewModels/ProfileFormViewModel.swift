import Foundation
import Combine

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
    @Published var dns1: String = ""
    @Published var dns2: String = ""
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

    // MARK: - Validation state
    @Published var ipError: String?
    @Published var maskError: String?
    @Published var gatewayError: String?
    @Published var dns1Error: String?
    @Published var ipv6Error: String?
    @Published var ipv6PrefixError: String?
    @Published var proxyHTTPPortError: String?
    @Published var proxyHTTPSPortError: String?
    @Published var proxySOCKSPortError: String?

    private var cancellables = Set<AnyCancellable>()
    let existingId: UUID?

    // MARK: - Init

    init(editing profile: NetworkProfile? = nil) {
        self.existingId = profile?.id
        if let p = profile {
            populate(from: p)
        }
        setupValidation()
    }

    // MARK: - Computed

    // ARC-M10: isValid est synchronisé avec NetworkProfile.isValid.
    // Contraintes communes (NetworkProfile.isValid lignes 82-93) :
    //   1. name non vide — vérifié ici via ipError/etc. et guard name
    //   2. interfaceName non vide — vérifié ici via selectedInterfaceName
    //   3. staticIP → IPv4 valide pour ipAddress, subnetMask, gateway (gateway peut être vide)
    //      → le ViewModel délègue à IPValidator via les erreurs réactives Combine
    //   4. ipv6 manual → IPv6 valide + prefixLength 1-128
    //      → idem via ipv6Error / ipv6PrefixError
    // Contraintes supplémentaires propres au formulaire (absentes de NetworkProfile.isValid) :
    //   5. Si proxy activé avec un host HTTP/HTTPS/SOCKS, le port doit être renseigné et valide.
    //      NetworkProfile ne valide pas le proxy car un profil persisté peut avoir un proxy
    //      partiellement configuré (ex: hôte sans port après migration de données).
    var isValid: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        guard !selectedInterfaceName.isEmpty else { return false }
        if ipMode == .staticIP {
            guard ipError == nil, maskError == nil, gatewayError == nil else { return false }
        }
        if ipv6Mode == .manual {
            guard ipv6Error == nil, ipv6PrefixError == nil else { return false }
        }
        if proxyEnabled {
            if !proxyHTTPHost.isEmpty && (proxyHTTPPort.isEmpty || proxyHTTPPortError != nil) { return false }
            if !proxyHTTPSReusesHTTP && !proxyHTTPSHost.isEmpty && (proxyHTTPSPort.isEmpty || proxyHTTPSPortError != nil) { return false }
            if !proxySOCKSHost.isEmpty && (proxySOCKSPort.isEmpty || proxySOCKSPortError != nil) { return false }
        }
        return true
    }

    var hasInterface: Bool { !selectedInterfaceName.isEmpty }

    var commonMasks: [String] {
        ["/8  → 255.0.0.0", "/16 → 255.255.0.0", "/24 → 255.255.255.0",
         "/25 → 255.255.255.128", "/26 → 255.255.255.192", "/28 → 255.255.255.240",
         "/30 → 255.255.255.252"]
    }

    // MARK: - Build profile

    func buildProfile() -> NetworkProfile {
        var p = NetworkProfile(
            name: name.trimmingCharacters(in: .whitespaces),
            interfaceName: selectedInterfaceName,
            interfaceDisplayName: selectedInterfaceDisplayName
        )
        if let id = existingId { p.id = id }
        p.icon = icon
        p.color = color
        p.groupName = groupName
        p.notes = notes
        p.ipMode = ipMode
        p.ipAddress = ipAddress
        p.subnetMask = subnetMask
        p.gateway = gateway
        p.dnsServers = buildDNSList()
        p.searchDomains = searchDomains
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        p.ipv6Mode = ipv6Mode
        p.ipv6Address = ipv6Address
        p.ipv6PrefixLength = ipv6PrefixLength

        p.proxy = ProxyConfig(
            isEnabled: proxyEnabled,
            httpHost: proxyHTTPHost.trimmingCharacters(in: .whitespaces),
            httpPort: proxyHTTPPort.trimmingCharacters(in: .whitespaces),
            httpsHost: proxyHTTPSHost.trimmingCharacters(in: .whitespaces),
            httpsPort: proxyHTTPSPort.trimmingCharacters(in: .whitespaces),
            httpsReusesHTTP: proxyHTTPSReusesHTTP,
            socksHost: proxySOCKSHost.trimmingCharacters(in: .whitespaces),
            socksPort: proxySOCKSPort.trimmingCharacters(in: .whitespaces),
            pacURL: proxyPACURL.trimmingCharacters(in: .whitespaces),
            bypassDomains: proxyBypassDomains.trimmingCharacters(in: .whitespaces)
        )

        p.isAutoSwitchEnabled = isAutoSwitchEnabled
        p.autoSwitchSSIDs = autoSwitchSSIDsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        p.updatedAt = Date()
        return p
    }

    func populate(from interface: NetworkInterface) {
        selectedInterfaceName = interface.bsdName
        selectedInterfaceDisplayName = interface.displayName
        if let ip = interface.ipv4Address, !ip.isEmpty {
            ipMode = .staticIP
            ipAddress = ip
            subnetMask = interface.subnetMask ?? "255.255.255.0"
            gateway = interface.gateway ?? ""
        }
        if !interface.dns.isEmpty {
            dns1 = interface.dns[0]
            dns2 = interface.dns.count > 1 ? interface.dns[1] : ""
        }
    }

    func applyDNSPreset(_ preset: DNSPreset) {
        dns1 = preset.servers.first ?? ""
        dns2 = preset.servers.count > 1 ? preset.servers[1] : ""
    }

    func applyMaskFromCIDR(_ cidr: Int) {
        let mask = cidrToMask(cidr)
        subnetMask = mask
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
        dns1 = p.dnsServers.first ?? ""
        dns2 = p.dnsServers.count > 1 ? p.dnsServers[1] : ""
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
    }

    private func buildDNSList() -> [String] {
        [dns1, dns2]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && IPValidator.isValidIPv4($0) }
    }

    private func setupValidation() {
        $ipAddress
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] value in
                guard let self, self.ipMode == .staticIP, !value.isEmpty else {
                    self?.ipError = nil; return
                }
                self.ipError = IPValidator.isValidIPv4(value) ? nil : "Adresse IP invalide"
            }
            .store(in: &cancellables)

        $subnetMask
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] value in
                guard let self, self.ipMode == .staticIP, !value.isEmpty else {
                    self?.maskError = nil; return
                }
                self.maskError = IPValidator.isValidIPv4(value) ? nil : "Masque invalide"
            }
            .store(in: &cancellables)

        $gateway
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] value in
                guard let self, !value.isEmpty else { self?.gatewayError = nil; return }
                self.gatewayError = IPValidator.isValidIPv4(value) ? nil : "Passerelle invalide"
            }
            .store(in: &cancellables)

        $dns1
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] value in
                guard let self, !value.isEmpty else { self?.dns1Error = nil; return }
                self.dns1Error = IPValidator.isValidIPv4(value) ? nil : "DNS invalide"
            }
            .store(in: &cancellables)

        // IPv6
        $ipv6Address
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] value in
                guard let self, self.ipv6Mode == .manual, !value.isEmpty else {
                    self?.ipv6Error = nil; return
                }
                self.ipv6Error = IPValidator.isValidIPv6(value) ? nil : "Adresse IPv6 invalide"
            }
            .store(in: &cancellables)

        $ipv6PrefixLength
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] value in
                guard let self, self.ipv6Mode == .manual, !value.isEmpty else {
                    self?.ipv6PrefixError = nil; return
                }
                if let n = Int(value), n >= 1, n <= 128 {
                    self.ipv6PrefixError = nil
                } else {
                    self.ipv6PrefixError = "Préfixe invalide (1-128)"
                }
            }
            .store(in: &cancellables)

        // Proxy ports
        $proxyHTTPPort
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] value in
                guard let self, self.proxyEnabled, !value.isEmpty else {
                    self?.proxyHTTPPortError = nil; return
                }
                self.proxyHTTPPortError = IPValidator.isValidPort(value) ? nil : "Port invalide (1-65535)"
            }
            .store(in: &cancellables)

        $proxyHTTPSPort
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] value in
                guard let self, self.proxyEnabled, !self.proxyHTTPSReusesHTTP, !value.isEmpty else {
                    self?.proxyHTTPSPortError = nil; return
                }
                self.proxyHTTPSPortError = IPValidator.isValidPort(value) ? nil : "Port invalide (1-65535)"
            }
            .store(in: &cancellables)

        $proxySOCKSPort
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] value in
                guard let self, self.proxyEnabled, !value.isEmpty else {
                    self?.proxySOCKSPortError = nil; return
                }
                self.proxySOCKSPortError = IPValidator.isValidPort(value) ? nil : "Port invalide (1-65535)"
            }
            .store(in: &cancellables)
    }

    private func cidrToMask(_ prefix: Int) -> String {
        let bits = prefix >= 32 ? UInt32.max : prefix > 0 ? ~(UInt32.max >> prefix) : 0
        return [bits >> 24, (bits >> 16) & 0xFF, (bits >> 8) & 0xFF, bits & 0xFF]
            .map { "\($0)" }.joined(separator: ".")
    }
}
