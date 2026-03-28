import Foundation
import SystemConfiguration
import Network
import Combine
import WidgetKit

#if canImport(CoreWLAN)
import CoreWLAN
#endif

// MARK: - NetworkService
// Lecture de la configuration réseau via SystemConfiguration + getifaddrs

@MainActor
final class NetworkService: ObservableObject {
    @Published private(set) var interfaces: [NetworkInterface] = []
    @Published private(set) var isRefreshing: Bool = false

    private var dynamicStore: SCDynamicStore?
    private var runLoopSource: CFRunLoopSource?
    private var refreshTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var fallbackTimer: Timer?
    /// Clé d'état du widget précédemment publié — évite les rechargements inutiles.
    private var lastPublishedWidgetKey: String = ""

    init() {
        setupDynamicStoreObserver()
        // Différer le premier refresh pour ne pas publier pendant la construction des vues
        Task { @MainActor [weak self] in
            self?.refresh()
        }
    }

    deinit {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        runLoopSource = nil
        if let store = dynamicStore {
            SCDynamicStoreSetDispatchQueue(store, nil)
        }
        dynamicStore = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
    }

    // MARK: - Public

    func refresh() {
        refreshTask?.cancel()
        refreshTask = Task {
            isRefreshing = true
            let result = await Task.detached(priority: .userInitiated) {
                Self.readInterfaces()
            }.value
            guard !Task.isCancelled else { return }
            interfaces = result
            isRefreshing = false
            ResoLogger.network.debug("Interfaces actualisées : \(result.count)")
            publishWidgetData()
        }
    }

    func interface(named bsdName: String) -> NetworkInterface? {
        interfaces.first { $0.bsdName == bsdName }
    }

    // MARK: - Widget Data

    /// Publie l'état réseau courant vers le widget via UserDefaults partagé.
    func publishWidgetData() {
        let active = interfaces.first { $0.isActive }
        let typeStr: String? = active.map {
            switch $0.type {
            case .wifi: return "wifi"
            case .ethernet: return "ethernet"
            default: return "other"
            }
        }

        // Comparer les champs affichés par le widget — ne recharger que si changement réel
        let newKey = "\(active?.displayName ?? "")|\(active?.ipv4Address ?? "")|\(typeStr ?? "")|\(active?.ssid ?? "")|\(active != nil)"
        guard newKey != lastPublishedWidgetKey else { return }
        lastPublishedWidgetKey = newKey

        let data = WidgetData(
            activeInterfaceName: active?.displayName,
            activeIP: active?.ipv4Address,
            interfaceType: typeStr,
            ssid: active?.ssid,
            isConnected: active != nil,
            lastUpdated: Date(),
            throughputSamples: nil,
            favoriteProfiles: nil
        )
        WidgetDataProvider.save(data)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Reading

    nonisolated static func readInterfaces() -> [NetworkInterface] {
        // 1. Récupère les infos IP via getifaddrs (Darwin)
        var ipMap = readIPAddresses()

        // 2. Récupère les métadonnées via SCNetworkInterface
        let scInterfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        var result: [NetworkInterface] = []

        let store = SCDynamicStoreCreate(nil, "Reso.read" as CFString, nil, nil)

        for scIface in scInterfaces {
            guard
                let bsdName = SCNetworkInterfaceGetBSDName(scIface) as? String,
                bsdName != "lo0"
            else { continue }

            let displayName = SCNetworkInterfaceGetLocalizedDisplayName(scIface) as? String ?? bsdName
            let typeStr = SCNetworkInterfaceGetInterfaceType(scIface) as? String ?? ""
            let interfaceType = mapType(typeStr, bsdName: bsdName)

            let ipInfo = ipMap[bsdName]

            // 3. Gateway & DNS depuis SCDynamicStore
            var gateway: String?
            var dns: [String] = []

            if let store = store {
                let ipv4Key = "State:/Network/Interface/\(bsdName)/IPv4" as CFString
                if let dict = SCDynamicStoreCopyValue(store, ipv4Key) as? [String: Any] {
                    gateway = dict["Router"] as? String
                }

                let dnsKey = "State:/Network/Interface/\(bsdName)/DNS" as CFString
                if let dict = SCDynamicStoreCopyValue(store, dnsKey) as? [String: Any] {
                    dns = dict["ServerAddresses"] as? [String] ?? []
                }

                // DNS global si l'interface n'en a pas
                if dns.isEmpty {
                    let globalDNSKey = "State:/Network/Global/DNS" as CFString
                    if let dict = SCDynamicStoreCopyValue(store, globalDNSKey) as? [String: Any] {
                        dns = dict["ServerAddresses"] as? [String] ?? []
                    }
                }
            }

            // 4. SSID Wi-Fi
            var ssid: String?
            if interfaceType == .wifi {
                ssid = readWiFiSSID(interface: bsdName)
            }

            let ipv4 = ipInfo?.ipv4
            let isActive = ipv4 != nil

            let iface = NetworkInterface(
                bsdName: bsdName,
                displayName: displayName,
                type: interfaceType,
                isActive: isActive,
                ipv4Address: ipv4,
                subnetMask: ipInfo?.mask,
                gateway: gateway,
                macAddress: ipInfo?.mac,
                dns: dns,
                ssid: ssid,
                ipv6Address: ipInfo?.ipv6
            )
            result.append(iface)
        }

        return result.sorted { $0.type.sortOrder < $1.type.sortOrder }
    }

    // MARK: - getifaddrs

    nonisolated private static func readIPAddresses() -> [String: (ipv4: String?, mask: String?, mac: String?, ipv6: String?)] {
        var map: [String: (ipv4: String?, mask: String?, mac: String?, ipv6: String?)] = [:]

        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return map }
        defer { freeifaddrs(ifaddr) }

        var ptr = ifaddr
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }

            let name = String(cString: current.pointee.ifa_name)
            guard let addr = current.pointee.ifa_addr else { continue }

            let family = addr.pointee.sa_family

            switch Int32(family) {
            case AF_INET:
                // IPv4
                var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { sin in
                    _ = inet_ntop(AF_INET, &sin.pointee.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN))
                }
                let ip = String(cString: buf)
                guard !ip.isEmpty, ip != "0.0.0.0" else { break }

                var maskStr: String?
                if let netmask = current.pointee.ifa_netmask {
                    var maskBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    netmask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { sin in
                        _ = inet_ntop(AF_INET, &sin.pointee.sin_addr, &maskBuf, socklen_t(INET_ADDRSTRLEN))
                    }
                    maskStr = String(cString: maskBuf)
                }

                let existing = map[name]
                map[name] = (ip, maskStr ?? existing?.mask, existing?.mac, existing?.ipv6)

            case AF_INET6:
                // IPv6 (on garde juste la première adresse link-local ou globale)
                var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { sin6 in
                    _ = inet_ntop(AF_INET6, &sin6.pointee.sin6_addr, &buf, socklen_t(INET6_ADDRSTRLEN))
                }
                let ip6 = String(cString: buf)
                if !ip6.isEmpty, map[name]?.ipv6 == nil {
                    let existing = map[name]
                    map[name] = (existing?.ipv4, existing?.mask, existing?.mac, ip6)
                }

            case AF_LINK:
                // MAC address — sockaddr_dl layout (Darwin <net/if_dl.h>):
                //   offset 0: sdl_len (u_char)
                //   offset 1: sdl_family (u_char)
                //   offset 2: sdl_index (u_short)
                //   offset 4: sdl_type (u_char)
                //   offset 5: sdl_nlen (u_char)
                //   offset 6: sdl_alen (u_char)
                //   offset 7: sdl_slen (u_char)
                //   offset 8: sdl_data[] (variable length — nlen + alen bytes)
                // On lit via raw pointer pour éviter de dépasser les 12 bytes du tableau statique.
                let rawAddr = UnsafeRawPointer(addr)
                let sdlNlen = Int(rawAddr.load(fromByteOffset: 5, as: UInt8.self))
                let sdlAlen = Int(rawAddr.load(fromByteOffset: 6, as: UInt8.self))
                guard sdlAlen == 6 else { break }
                let macOffset = 8 + sdlNlen   // sdl_data commence à l'offset 8
                let mac = (0..<6).map { i in
                    String(format: "%02x", rawAddr.load(fromByteOffset: macOffset + i, as: UInt8.self))
                }.joined(separator: ":")
                if mac != "00:00:00:00:00:00" {
                    let existing = map[name]
                    map[name] = (existing?.ipv4, existing?.mask, mac, existing?.ipv6)
                }

            default:
                break
            }
        }
        return map
    }

    // MARK: - Wi-Fi SSID

    nonisolated private static func readWiFiSSID(interface: String) -> String? {
        #if canImport(CoreWLAN)
        let client = CWWiFiClient.shared()
        if let iface = client.interface(withName: interface) {
            return iface.ssid()
        }
        #endif
        return nil
    }

    // MARK: - Type mapping

    nonisolated private static func mapType(_ scType: String, bsdName: String) -> NetworkInterface.InterfaceType {
        // SCNetworkInterfaceType constants
        if scType == "IEEE80211" { return .wifi }
        if scType == "Ethernet" {
            if bsdName.hasPrefix("bridge") || bsdName.hasPrefix("vlan") { return .thunderbolt }
            return .ethernet
        }
        if bsdName.hasPrefix("utun") || bsdName.hasPrefix("ipsec") || bsdName.hasPrefix("ppp") { return .vpn }
        return .other
    }

    // MARK: - SCDynamicStore observer

    private func setupDynamicStoreObserver() {
        // Callback C : récupère self via le pointeur info du contexte
        let callback: SCDynamicStoreCallBack = { _, _, info in
            guard let info else { return }
            let service = Unmanaged<NetworkService>.fromOpaque(info).takeUnretainedValue()
            Task { @MainActor in
                service.scheduleRefresh()
            }
        }

        var context = SCDynamicStoreContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        guard let store = SCDynamicStoreCreate(
            nil,
            "com.reso.app.observer" as CFString,
            callback,
            &context
        ) else {
            ResoLogger.network.error("SCDynamicStoreCreate échoué, fallback sur timer")
            setupTimerFallback()
            return
        }

        self.dynamicStore = store

        // Patterns à surveiller : changement IP, IPv6, Link (câble), DNS global
        let patterns: [CFString] = [
            "State:/Network/Interface/.*/IPv4" as CFString,
            "State:/Network/Interface/.*/IPv6" as CFString,
            "State:/Network/Interface/.*/Link" as CFString,
            "State:/Network/Global/DNS" as CFString,
            "State:/Network/Global/IPv4" as CFString,
        ]

        SCDynamicStoreSetNotificationKeys(store, nil, patterns as CFArray)

        guard let rls = SCDynamicStoreCreateRunLoopSource(nil, store, 0) else {
            ResoLogger.network.error("SCDynamicStoreCreateRunLoopSource échoué, fallback sur timer")
            setupTimerFallback()
            return
        }

        self.runLoopSource = rls
        CFRunLoopAddSource(CFRunLoopGetMain(), rls, .defaultMode)
        ResoLogger.network.info("SCDynamicStore observer actif — notifications push réseau")
    }

    /// Debounce : évite les rafales de callbacks lors de changements multiples simultanés
    private func scheduleRefresh() {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            refresh()
        }
    }

    /// Fallback si SCDynamicStore échoue (ne devrait pas arriver en usage normal).
    /// Intervalle conservateur (30s) pour préserver la batterie.
    private func setupTimerFallback() {
        let timer = Timer(timeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fallbackTimer = timer
        ResoLogger.network.warning("Mode polling actif (30s) — SCDynamicStore indisponible")
    }
}

// MARK: - IPValidator (utilitaire réseau)

enum IPValidator {
    static func isValidIPv4(_ string: String) -> Bool {
        guard !string.isEmpty else { return false }
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard let n = Int(part), n >= 0, n <= 255 else { return false }
            return true
        }
    }

    static func isValidIPv6(_ string: String) -> Bool {
        var sin6 = sockaddr_in6()
        return inet_pton(AF_INET6, string, &sin6.sin6_addr) == 1
    }

    static func prefixLength(from mask: String) -> Int {
        let parts = mask.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return 0 }
        let value = parts.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        return value.nonzeroBitCount
    }

    static func isValidPort(_ string: String) -> Bool {
        guard let n = Int(string), n > 0, n <= 65535 else { return false }
        return true
    }

    static func isInSameSubnet(_ ip1: String, _ ip2: String, mask: String) -> Bool {
        func toUInt32(_ s: String) -> UInt32? {
            let parts = s.split(separator: ".").compactMap { UInt32($0) }
            guard parts.count == 4 else { return nil }
            return (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3]
        }
        guard let a = toUInt32(ip1), let b = toUInt32(ip2), let m = toUInt32(mask) else { return false }
        return (a & m) == (b & m)
    }
}
