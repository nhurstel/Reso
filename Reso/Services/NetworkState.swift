import Foundation
import SystemConfiguration

// MARK: - NetworkState
// Snapshot of SCDynamicStore. The parsing is pure: it only depends on the dictionary read.

struct NetworkState {

    /// What the system publishes for an interface.
    struct Details: Equatable {
        var gateway: String?
        /// Servers actually in use (manual setting, otherwise DHCP).
        var dns: [String] = []
        /// Servers entered in System Settings; empty if provided by DHCP.
        var configuredDNS: [String] = []
        var ipv4Method: NetworkInterface.IPv4Method?
        /// Cable plugged in or Wi-Fi associated; nil if the interface has no physical link.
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

        // A card can carry several services: prefer the one that has an address.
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

// MARK: - Reading the system

extension NetworkState {

    /// Keys read and watched: settings of each service, link, Wi-Fi network, default route.
    static let watchedKeys = [
        "State:/Network/Service/[^/]+/(IPv4|DNS)",
        "Setup:/Network/Service/[^/]+/(IPv4|IPv6|DNS|Proxies|Interface)",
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

// MARK: - NetworkStateObserver

/// Calls `onChange` at each change of the watched keys, until it is released.
final class NetworkStateObserver {

    private final class Callback: Sendable {
        let onChange: @Sendable () -> Void
        init(_ onChange: @escaping @Sendable () -> Void) { self.onChange = onChange }
    }

    private let store: SCDynamicStore

    /// Nil if the system refuses.
    init?(onChange: @escaping @Sendable () -> Void) {
        // The store keeps the callback alive: no call can reach a released object.
        let callback = Callback(onChange)
        var context = SCDynamicStoreContext(
            version: 0,
            info: Unmanaged.passUnretained(callback).toOpaque(),
            retain: { UnsafeRawPointer(Unmanaged<Callback>.fromOpaque($0).retain().toOpaque()) },
            release: { Unmanaged<Callback>.fromOpaque($0).release() },
            copyDescription: nil)
        let store = withExtendedLifetime(callback) {
            SCDynamicStoreCreate(nil, "com.reso.app.observer" as CFString, { _, _, info in
                guard let info else { return }
                Unmanaged<Callback>.fromOpaque(info).takeUnretainedValue().onChange()
            }, &context)
        }
        guard let store,
              SCDynamicStoreSetNotificationKeys(store, nil, NetworkState.watchedKeys as CFArray),
              SCDynamicStoreSetDispatchQueue(store, DispatchQueue(label: "com.reso.network.observer"))
        else { return nil }
        self.store = store
    }

    deinit { SCDynamicStoreSetDispatchQueue(store, nil) }
}
