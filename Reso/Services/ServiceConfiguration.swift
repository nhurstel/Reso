import Foundation
import SystemConfiguration

// MARK: - ServiceConfiguration
// Réglages enregistrés d'un service réseau : ce qui est configuré, pas le bail obtenu.
// Lecture sans privilège ; sert au retour arrière et à distinguer DHCP d'une IP fixe.

struct ServiceConfiguration: Equatable, Sendable {

    enum IPv4: Equatable, Sendable {
        case dhcp
        case manual(address: String, mask: String, router: String?)
        case other(String)
    }

    enum IPv6: Equatable, Sendable {
        case automatic
        case off
        case manual(address: String, prefix: Int, router: String?)
        case other(String)
    }

    struct Endpoint: Equatable, Sendable {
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

// MARK: - Lecture des dictionnaires SystemConfiguration

extension ServiceConfiguration {

    /// - Parameter ipv6: nil si le protocole est absent ou désactivé.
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

    /// Nom du service (« Wi-Fi ») et réglages de l'interface BSD donnée.
    /// `networksetup` attend ce nom, pas « en0 ».
    static func read(bsdName: String) -> Result? {
        guard let service = service(for: bsdName),
              let name = SCNetworkServiceGetName(service) as String? else { return nil }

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

    private static func service(for bsdName: String) -> SCNetworkService? {
        // Seulement la configuration réseau active : la même interface peut avoir
        // un service différent dans chaque « Position » de macOS.
        guard let prefs = SCPreferencesCreate(nil, "Reso" as CFString, nil),
              let set = SCNetworkSetCopyCurrent(prefs),
              let services = SCNetworkSetCopyServices(set) as? [SCNetworkService] else { return nil }
        return services.first { service in
            guard SCNetworkServiceGetEnabled(service),
                  let interface = SCNetworkServiceGetInterface(service) else { return false }
            return SCNetworkInterfaceGetBSDName(interface) as String? == bsdName
        }
    }
}
