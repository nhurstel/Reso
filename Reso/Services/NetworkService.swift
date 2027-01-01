import Foundation
import SystemConfiguration
import Network
import Combine

#if canImport(CoreWLAN)
import CoreWLAN
#endif

// MARK: - NetworkService
// Reads the network configuration through SystemConfiguration + getifaddrs

@MainActor
final class NetworkService: ObservableObject {
    @Published private(set) var interfaces: [NetworkInterface] = []
    @Published private(set) var isRefreshing: Bool = false

    private var observer: NetworkStateObserver?
    private var refreshTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private let read: @Sendable () -> [NetworkInterface]

    /// - Parameters:
    ///   - observesSystem: follow network changes (disabled in tests).
    ///   - read: reads the interfaces, off the main thread.
    init(
        observesSystem: Bool = true,
        read: @escaping @Sendable () -> [NetworkInterface] = { NetworkService.readInterfaces() }
    ) {
        self.read = read
        guard observesSystem else { return }
        observeSystem()
        // Defer the first refresh so as not to publish while views are being built
        Task { @MainActor [weak self] in
            self?.refresh()
        }
    }

    // MARK: - Public

    func refresh() {
        refreshTask?.cancel()
        refreshTask = Task { await reload() }
    }

    /// Reads the interfaces again and waits for the result.
    func reload() async {
        isRefreshing = true
        let read = read
        let result = await Task.detached(priority: .userInitiated) { read() }.value
        guard !Task.isCancelled else { return }   // a more recent read took over
        interfaces = result
        isRefreshing = false
        ResoLogger.network.debug("Interfaces refreshed: \(result.count)")
    }

    func interface(named bsdName: String) -> NetworkInterface? {
        interfaces.first { $0.bsdName == bsdName }
    }

    /// Preselection of a screen until the user chooses: the interface connected
    /// to the Internet, otherwise the first active one. None is presented as "primary".
    var suggestedInterface: NetworkInterface? { Self.suggested(in: interfaces) }

    nonisolated static func suggested(in interfaces: [NetworkInterface]) -> NetworkInterface? {
        interfaces.first { $0.isActive && $0.hasDefaultRoute } ?? interfaces.first { $0.isActive }
    }

    // MARK: - Reading

    nonisolated static func readInterfaces() -> [NetworkInterface] {
        // 1. Get the IP information through getifaddrs (Darwin)
        let ipMap = readIPAddresses()

        // 2. Get the metadata through SCNetworkInterface
        let scInterfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        var result: [NetworkInterface] = []

        // 3. Gateway, DNS, link and addressing mode, per network service
        let state = NetworkState.read()
        let configurations = ServiceConfigurationReader.readAll()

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

            // 4. Wi-Fi SSID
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
                ipv6Address: preferredIPv6(ipInfo?.ipv6 ?? []),
                isLinkActive: details.isLinkActive ?? isActive,
                hasDefaultRoute: details.hasDefaultRoute,
                ipv4Method: details.ipv4Method,
                configuration: configurations[bsdName]
            )
            result.append(iface)
        }

        return result.sorted { $0.type.sortOrder < $1.type.sortOrder }
    }

    // MARK: - getifaddrs

    private struct Addresses {
        var ipv4: String?
        var mask: String?
        var mac: String?
        var ipv6: [String] = []
    }

    nonisolated private static func readIPAddresses() -> [String: Addresses] {
        var map: [String: Addresses] = [:]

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

                map[name, default: Addresses()].ipv4 = ip
                if let maskStr { map[name]?.mask = maskStr }

            case AF_INET6:
                // IPv6: an interface usually has several
                var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { sin6 in
                    _ = inet_ntop(AF_INET6, &sin6.pointee.sin6_addr, &buf, socklen_t(INET6_ADDRSTRLEN))
                }
                let ip6 = String(cString: buf)
                if !ip6.isEmpty { map[name, default: Addresses()].ipv6.append(ip6) }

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
                // Read through a raw pointer to avoid going past the 12 bytes of the static array.
                let rawAddr = UnsafeRawPointer(addr)
                let sdlNlen = Int(rawAddr.load(fromByteOffset: 5, as: UInt8.self))
                let sdlAlen = Int(rawAddr.load(fromByteOffset: 6, as: UInt8.self))
                guard sdlAlen == 6 else { break }
                let macOffset = 8 + sdlNlen   // sdl_data starts at offset 8
                let mac = (0..<6).map { i in
                    String(format: "%02x", rawAddr.load(fromByteOffset: macOffset + i, as: UInt8.self))
                }.joined(separator: ":")
                if mac != "00:00:00:00:00:00" { map[name, default: Addresses()].mac = mac }

            default:
                break
            }
        }
        return map
    }

    /// Address shown for an interface that has several.
    /// Global, otherwise private (`fc00::/7`), otherwise limited to the local link (`fe80::/10`).
    nonisolated static func preferredIPv6(_ addresses: [String]) -> String? {
        func scope(_ address: String) -> Int {
            guard let first = address.split(separator: ":").first.flatMap({ UInt16($0, radix: 16) }) else { return 0 }
            if first & 0xFFC0 == 0xFE80 { return 2 }
            return first & 0xFE00 == 0xFC00 ? 1 : 0
        }
        // `min` keeps the first of equal addresses, in the order of the system.
        return addresses.min { scope($0) < scope($1) }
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

    // MARK: - System changes

    private func observeSystem() {
        observer = NetworkStateObserver { [weak self] in
            Task { @MainActor in self?.scheduleRefresh() }
        }
        guard observer == nil else { return }
        // Should not happen in normal use. 30 s preserves the battery.
        ResoLogger.network.warning("SCDynamicStore unavailable, polling every 30 s")
        Task { [weak self] in
            while self != nil {
                self?.refresh()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    /// Debounce: avoids bursts of callbacks when several changes happen at once
    private func scheduleRefresh() {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            refresh()
        }
    }
}
