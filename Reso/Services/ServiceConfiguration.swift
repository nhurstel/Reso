import Foundation
import SystemConfiguration

// MARK: - ServiceConfiguration
// Saved settings of a network service: what is configured, not the lease obtained.
// Read without privileges; used to roll back and to tell DHCP from a fixed IP address.

struct ServiceConfiguration: Hashable, Sendable {

    enum IPv4: Hashable, Sendable {
        case dhcp
        case manual(address: String, mask: String, router: String?)
        case other(String)
    }

    enum IPv6: Hashable, Sendable {
        case automatic
        case off
        case manual(address: String, prefix: Int, router: String?)
        case other(String)
    }

    struct Endpoint: Hashable, Sendable {
        let host: String
        let port: Int
    }

    var ipv4: IPv4 = .dhcp
    var ipv6: IPv6 = .automatic
    var dnsServers: [String] = []
    var searchDomains: [String] = []
    var webProxy: Endpoint?
    var secureWebProxy: Endpoint?
    var socksProxy: Endpoint?
    var pacURL: String?
    var bypassDomains: [String] = []
}

// MARK: - Comparing

extension ServiceConfiguration {

    /// Same settings written differently ("2001:DB8::0:1"), or without effect, become identical.
    var normalized: ServiceConfiguration {
        var copy = self
        if case .manual(let address, let prefix, let router) = ipv6 {
            copy.ipv6 = .manual(
                address: IPValidator.canonical(address), prefix: prefix, router: router.map(IPValidator.canonical))
        }
        copy.dnsServers = dnsServers.map(IPValidator.canonical)
        // Without a proxy, the bypass list has no effect, and Reso does not write it.
        if !hasProxy { copy.bypassDomains = [] }
        return copy
    }

    var hasProxy: Bool { webProxy != nil || secureWebProxy != nil || socksProxy != nil || pacURL != nil }
}

// MARK: - Reading the SystemConfiguration dictionaries

extension ServiceConfiguration {

    /// - Parameter ipv6: nil if the protocol is missing or disabled.
    init(ipv4: [String: Any]?, ipv6: [String: Any]?, dns: [String: Any]?, proxies: [String: Any]?) {
        let method = ipv4?["ConfigMethod"] as? String ?? "Off"
        if method == "DHCP" {
            self.ipv4 = .dhcp
        } else if method == "Manual",
                  let address = (ipv4?["Addresses"] as? [String])?.first,
                  let mask = (ipv4?["SubnetMasks"] as? [String])?.first {
            self.ipv4 = .manual(address: address, mask: mask, router: Self.text(ipv4?["Router"]))
        } else {
            self.ipv4 = .other(method)
        }

        switch ipv6?["ConfigMethod"] as? String {
        case nil, "Off":
            self.ipv6 = .off
        case "Automatic":
            self.ipv6 = .automatic
        case let method?:
            if method == "Manual",
               let address = (ipv6?["Addresses"] as? [String])?.first,
               let prefix = (ipv6?["PrefixLength"] as? [Int])?.first {
                self.ipv6 = .manual(address: address, prefix: prefix, router: Self.text(ipv6?["Router"]))
            } else {
                self.ipv6 = .other(method)
            }
        }

        dnsServers = dns?["ServerAddresses"] as? [String] ?? []
        searchDomains = dns?["SearchDomains"] as? [String] ?? []
        webProxy = Self.endpoint(proxies, "HTTP")
        secureWebProxy = Self.endpoint(proxies, "HTTPS")
        socksProxy = Self.endpoint(proxies, "SOCKS")
        if proxies?["ProxyAutoConfigEnable"] as? Int == 1 {
            pacURL = Self.text(proxies?["ProxyAutoConfigURLString"])
        }
        bypassDomains = proxies?["ExceptionsList"] as? [String] ?? []
    }

    private static func endpoint(_ proxies: [String: Any]?, _ kind: String) -> Endpoint? {
        guard proxies?["\(kind)Enable"] as? Int == 1,
              let host = text(proxies?["\(kind)Proxy"]),
              let port = proxies?["\(kind)Port"] as? Int else { return nil }
        return Endpoint(host: host, port: port)
    }

    private static func text(_ value: Any?) -> String? {
        (value as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}

// MARK: - ServiceConfigurationReader

enum ServiceConfigurationReader {

    typealias Result = (service: String, configuration: ServiceConfiguration)

    /// Service name ("Wi-Fi") and settings of the given BSD interface.
    /// `networksetup` expects this name, not "en0".
    static func read(bsdName: String) -> Result? {
        services().first { self.bsdName(of: $0) == bsdName }.flatMap(read)
    }

    /// Settings of each interface that has a service, by BSD name.
    static func readAll() -> [String: ServiceConfiguration] {
        Dictionary(services().compactMap { service in
            guard let bsdName = bsdName(of: service), let result = read(service) else { return nil }
            return (bsdName, result.configuration)
        }) { first, _ in first }
    }

    private static func read(_ service: SCNetworkService) -> Result? {
        guard let name = SCNetworkServiceGetName(service) as String? else { return nil }

        func settings(_ type: CFString) -> [String: Any]? {
            guard let proto = SCNetworkServiceCopyProtocol(service, type),
                  SCNetworkProtocolGetEnabled(proto) else { return nil }
            return SCNetworkProtocolGetConfiguration(proto) as? [String: Any]
        }
        return (name, ServiceConfiguration(
            ipv4: settings(kSCNetworkProtocolTypeIPv4),
            ipv6: settings(kSCNetworkProtocolTypeIPv6),
            dns: settings(kSCNetworkProtocolTypeDNS),
            proxies: settings(kSCNetworkProtocolTypeProxies)
        ))
    }

    /// Only the active network configuration: the same interface can have
    /// a different service in each macOS network location.
    private static func services() -> [SCNetworkService] {
        guard let prefs = SCPreferencesCreate(nil, "Reso" as CFString, nil),
              let set = SCNetworkSetCopyCurrent(prefs),
              let services = SCNetworkSetCopyServices(set) as? [SCNetworkService] else { return [] }
        return services.filter(SCNetworkServiceGetEnabled)
    }

    private static func bsdName(of service: SCNetworkService) -> String? {
        SCNetworkServiceGetInterface(service).flatMap(SCNetworkInterfaceGetBSDName) as String?
    }
}
