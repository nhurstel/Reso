import Foundation
import SystemConfiguration
import Network
import Combine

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
    private let read: @Sendable () -> [NetworkInterface]

    /// - Parameters:
    ///   - observesSystem: suivre les changements réseau (désactivé dans les tests).
    ///   - read: lecture des interfaces, exécutée hors du thread principal.
    init(
        observesSystem: Bool = true,
        read: @escaping @Sendable () -> [NetworkInterface] = { NetworkService.readInterfaces() }
    ) {
        self.read = read
        guard observesSystem else { return }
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
        refreshTask = Task { await reload() }
    }

    /// Relit les interfaces et attend le résultat.
    func reload() async {
        isRefreshing = true
        let read = read
        let result = await Task.detached(priority: .userInitiated) { read() }.value
        guard !Task.isCancelled else { return }   // une lecture plus récente a pris le relais
        interfaces = result
        isRefreshing = false
        ResoLogger.network.debug("Interfaces actualisées : \(result.count)")
    }

    func interface(named bsdName: String) -> NetworkInterface? {
        interfaces.first { $0.bsdName == bsdName }
    }

    /// Présélection d'un écran tant que l'utilisateur n'a rien choisi : l'interface reliée
    /// à Internet, à défaut la première active. Aucune n'est présentée comme « principale ».
    var suggestedInterface: NetworkInterface? { Self.suggested(in: interfaces) }

    nonisolated static func suggested(in interfaces: [NetworkInterface]) -> NetworkInterface? {
        interfaces.first { $0.isActive && $0.hasDefaultRoute } ?? interfaces.first { $0.isActive }
    }

    // MARK: - Reading

    nonisolated static func readInterfaces() -> [NetworkInterface] {
        // 1. Récupère les infos IP via getifaddrs (Darwin)
        let ipMap = readIPAddresses()

        // 2. Récupère les métadonnées via SCNetworkInterface
        let scInterfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        var result: [NetworkInterface] = []

        // 3. Passerelle, DNS, lien et mode d'adressage, par service réseau
        let state = NetworkState.read()

        for scIface in scInterfaces {
            guard
                let bsdName = SCNetworkInterfaceGetBSDName(scIface) as? String,
                bsdName != "lo0"
            else { continue }

            let displayName = SCNetworkInterfaceGetLocalizedDisplayName(scIface) as? String ?? bsdName
            let typeStr = SCNetworkInterfaceGetInterfaceType(scIface) as? String ?? ""
            let interfaceType = mapType(typeStr, bsdName: bsdName)

            let ipInfo = ipMap[bsdName]

            let details = state.details(for: bsdName)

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
                gateway: details.gateway,
                macAddress: ipInfo?.mac,
                dns: details.dns,
                ssid: ssid,
                ipv6Address: ipInfo?.ipv6,
                isLinkActive: details.isLinkActive ?? isActive,
                hasDefaultRoute: details.hasDefaultRoute,
                ipv4Method: details.ipv4Method,
                configuredDNS: details.configuredDNS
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

        SCDynamicStoreSetNotificationKeys(store, nil, NetworkState.watchedKeys as CFArray)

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
