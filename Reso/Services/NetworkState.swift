import Foundation
import SystemConfiguration

// MARK: - NetworkState
// Photographie de SCDynamicStore. L'analyse est pure : elle ne dépend que du dictionnaire lu.

struct NetworkState {

    /// Ce que le système publie pour une interface.
    struct Details: Equatable {
        var gateway: String?
        /// Serveurs réellement utilisés (réglage manuel, sinon DHCP).
        var dns: [String] = []
        /// Serveurs saisis dans les Réglages ; vide si fournis par DHCP.
        var configuredDNS: [String] = []
        var ipv4Method: NetworkInterface.IPv4Method?
        /// Câble branché ou Wi-Fi associé ; nil si l'interface n'a pas de lien physique.
        var isLinkActive: Bool?
        var hasDefaultRoute = false
    }

    private let store: [String: Any]
    private let serviceIDs: [String: [String]]

    init(store: [String: Any]) {
        self.store = store
        var ids: [String: Set<String>] = [:]
        for (key, value) in store {
            let parts = key.components(separatedBy: "/")   // Setup:/Network/Service/<id>/Interface
            guard parts.count == 5, parts[2] == "Service", let fields = value as? [String: Any],
                  let device = (fields["DeviceName"] ?? fields["InterfaceName"]) as? String else { continue }
            ids[device, default: []].insert(parts[3])
        }
        serviceIDs = ids.mapValues { $0.sorted() }
    }

    func details(for bsdName: String) -> Details {
        var details = Details()
        details.isLinkActive = fields("State:/Network/Interface/\(bsdName)/Link")["Active"] as? Bool
        details.hasDefaultRoute = fields("State:/Network/Global/IPv4")["PrimaryInterface"] as? String == bsdName

        // Une carte peut porter plusieurs services : préférer celui qui a une adresse.
        let ids = serviceIDs[bsdName] ?? []
        if let id = ids.first(where: { store["State:/Network/Service/\($0)/IPv4"] != nil }) ?? ids.first {
            details.gateway = fields("State:/Network/Service/\(id)/IPv4")["Router"] as? String
            details.configuredDNS = servers("Setup:/Network/Service/\(id)/DNS")
            details.dns = details.configuredDNS.isEmpty
                ? servers("State:/Network/Service/\(id)/DNS")
                : details.configuredDNS
            switch fields("Setup:/Network/Service/\(id)/IPv4")["ConfigMethod"] as? String {
            case nil:      break
            case "DHCP":   details.ipv4Method = .dhcp
            case "Manual": details.ipv4Method = .manual
            default:       details.ipv4Method = .other
            }
        }
        if details.dns.isEmpty, details.hasDefaultRoute {
            details.dns = servers("State:/Network/Global/DNS")
        }
        return details
    }

    private func fields(_ key: String) -> [String: Any] { store[key] as? [String: Any] ?? [:] }

    private func servers(_ key: String) -> [String] { fields(key)["ServerAddresses"] as? [String] ?? [] }
}

// MARK: - Lecture du système

extension NetworkState {

    /// Clés lues et surveillées : adresses, DNS et mode de chaque service, lien, réseau Wi-Fi, route par défaut.
    static let watchedKeys = [
        "State:/Network/Service/[^/]+/(IPv4|DNS)",
        "Setup:/Network/Service/[^/]+/(IPv4|DNS|Interface)",
        "State:/Network/Interface/[^/]+/(IPv4|IPv6|Link|AirPort)",
        "State:/Network/Global/(IPv4|DNS)",
    ]

    static func read() -> NetworkState {
        guard let store = SCDynamicStoreCreate(nil, "Reso.read" as CFString, nil, nil),
              let values = SCDynamicStoreCopyMultiple(store, nil, watchedKeys as CFArray) as? [String: Any]
        else { return NetworkState(store: [:]) }
        return NetworkState(store: values)
    }
}
