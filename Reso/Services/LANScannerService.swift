import Foundation
import Network

// MARK: - ScanCounter (thread-safe progress counter)

actor ScanCounter {
    private var count = 0

    func increment() -> Int {
        count += 1
        return count
    }
}

// MARK: - LANScanner

/// What a scan asks of the network. Replaced in tests, which contact no device.
struct LANScanner: Sendable {
    typealias ARPEntry = (ip: String, mac: String, hostname: String?)
    typealias Service = (name: String, type: String)

    var readARPTable: @Sendable (_ interface: String) async -> [ARPEntry]
    var pingSweep: @Sendable (
        _ ips: [String],
        _ onHostFound: @escaping @Sendable (_ ip: String, _ milliseconds: Double) -> Void,
        _ onProgress: @escaping @Sendable (_ scanned: Int, _ total: Int) -> Void
    ) async -> Void
    var reverseLookup: @Sendable (_ ip: String) async -> String?
    var discoverServices: @Sendable () async -> [Service]
    var resolveService: @Sendable (_ name: String) async -> String?
    var wake: @Sendable (_ macAddress: String, _ broadcastAddress: String) throws -> Void

    static let live = LANScanner(
        readARPTable: { await LANScannerService.readARPTable(interface: $0) },
        pingSweep: { await LANScannerService.pingSweep(ips: $0, onHostFound: $1, onProgress: $2) },
        reverseLookup: { await LANScannerService.reverseLookup($0) },
        discoverServices: { await LANScannerService.discoverBonjourServiceNames() },
        resolveService: { await LANScannerService.resolveServiceToIP($0) },
        wake: { try WoLService.wake(macAddress: $0, broadcastAddress: $1) })
}

// MARK: - LANScannerService
// Host discovery on the local network: ping sweep, ARP, host name, Bonjour.
// No root privileges needed.

enum LANScannerService {

    // MARK: - IP Range Calculation

    /// Computes all host IP addresses of the subnet.
    /// Returns an empty array if the subnet is too large (> /22 = 1024 hosts)
    /// or if the parameters are invalid.
    static func calculateIPRange(ip: String, mask: String) -> [String] {
        guard IPValidator.isValidIPv4(ip), IPValidator.isValidIPv4(mask) else { return [] }

        let prefix = IPValidator.prefixLength(from: mask)
        guard prefix >= 22 else {
            ResoLogger.scanner.warning("Subnet too large: /\(prefix), maximum /22")
            return []
        }

        let ipNum = ipToUInt32(ip)
        let maskNum = ipToUInt32(mask)
        let network = ipNum & maskNum
        let broadcast = network | ~maskNum

        // Exclude the network and broadcast addresses
        guard broadcast > network + 1 else { return [] }

        var result: [String] = []
        result.reserveCapacity(Int(broadcast - network - 1))
        for addr in (network + 1)..<broadcast {
            result.append(uint32ToIP(addr))
        }
        return result
    }

    /// Converts an IPv4 address to UInt32.
    static func ipToUInt32(_ ip: String) -> UInt32 {
        let parts = ip.split(separator: ".").compactMap { UInt32($0) }
        guard parts.count == 4 else { return 0 }
        return (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3]
    }

    /// Converts a UInt32 to an IPv4 address string.
    static func uint32ToIP(_ value: UInt32) -> String {
        "\(value >> 24 & 0xFF).\(value >> 16 & 0xFF).\(value >> 8 & 0xFF).\(value & 0xFF)"
    }

    // MARK: - Ping Sweep

    /// Pings all addresses with limited concurrency.
    /// Calls onHostFound(ip, responseTimeMs) for each host that responds.
    /// Calls onProgress(scanned, total) to report progress.
    static func pingSweep(
        ips: [String],
        concurrency: Int = 50,
        onHostFound: @escaping @Sendable (String, Double) -> Void,
        onProgress: @escaping @Sendable (Int, Int) -> Void
    ) async {
        let total = ips.count
        let counter = ScanCounter()

        await withTaskGroup(of: Void.self) { group in
            var launched = 0

            for ip in ips {
                if Task.isCancelled { break }
                // Limit concurrency
                if launched >= concurrency {
                    _ = await group.next()
                }
                launched += 1

                group.addTask {
                    if let ms = await Self.pingSingle(ip: ip) {
                        onHostFound(ip, ms)
                    }
                    let current = await counter.increment()
                    onProgress(current, total)
                }
            }
        }
    }

    /// Pings a single host. Returns the response time in ms, or nil if unreachable.
    static func pingSingle(ip: String) async -> Double? {
        guard let output = try? await ProcessRunner.run("/sbin/ping", ["-n", "-c", "1", "-t", "1", ip], timeout: 3),
              output.succeeded else { return nil }
        return parseRTT(from: output.stdout)
    }

    /// Extracts the RTT from the ping output: "time=1.234 ms"
    static func parseRTT(from output: String) -> Double? {
        guard let range = output.range(of: #"time[=<](\d+\.?\d*)"#, options: .regularExpression) else {
            return nil
        }
        let match = String(output[range])
        // Remove "time=" or "time<"
        let numStr = match.replacingOccurrences(of: "time=", with: "")
            .replacingOccurrences(of: "time<", with: "")
        return Double(numStr)
    }

    // MARK: - ARP Table

    /// Reads the ARP table of an interface. `-n`: no name resolution, which used to block for several seconds.
    static func readARPTable(interface: String? = nil) async -> [(ip: String, mac: String, hostname: String?)] {
        do {
            let output = try await ProcessRunner.run("/usr/sbin/arp", ["-an"], timeout: 5)
            return parseARPOutput(output.stdout, filterInterface: interface)
        } catch {
            ResoLogger.scanner.error("ARP read error: \(error.localizedDescription)")
            return []
        }
    }

    /// Parses the output of `arp -a`.
    /// Format: "hostname (IP) at MAC on interface ifscope [type]"
    /// or      "? (IP) at MAC on interface ifscope [type]"
    static func parseARPOutput(_ output: String, filterInterface: String? = nil) -> [(ip: String, mac: String, hostname: String?)] {
        var results: [(ip: String, mac: String, hostname: String?)] = []

        for line in output.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            // Extract the IP address between parentheses
            guard let openParen = trimmed.firstIndex(of: "("),
                  let closeParen = trimmed.firstIndex(of: ")") else { continue }

            let ip = String(trimmed[trimmed.index(after: openParen)..<closeParen])
            guard IPValidator.isValidIPv4(ip) else { continue }

            // Extract the host name before the parenthesis
            let hostnameRaw = String(trimmed[trimmed.startIndex..<openParen])
                .trimmingCharacters(in: .whitespaces)
            let hostname: String? = (hostnameRaw == "?" || hostnameRaw.isEmpty) ? nil : hostnameRaw

            // Extract the MAC address after "at "
            guard let atRange = trimmed.range(of: " at ") else { continue }
            let afterAt = String(trimmed[atRange.upperBound...])
            let macCandidate = afterAt.components(separatedBy: " ").first ?? ""

            // Check that it is a valid MAC address (not "(incomplete)")
            guard macCandidate.contains(":"), macCandidate.count >= 11 else { continue }

            // Filter by interface if requested
            if let iface = filterInterface {
                // Compare the whole name: "en1" is also the beginning of "en10".
                let name = trimmed.range(of: " on ").map { trimmed[$0.upperBound...].prefix { $0 != " " } }
                guard name.map(String.init) == iface else { continue }
            }

            results.append((ip: ip, mac: macCandidate, hostname: hostname))
        }

        return results
    }

    // MARK: - Hostname Resolution (forward: name.local → IP)

    /// Collects Bonjour services until the timeout and returns (name, type) pairs.
    /// Thread-safe through NSLock; duplicates are filtered out.
    static func discoverBonjourServiceNames(
        timeout: TimeInterval = 5.0
    ) async -> [(name: String, type: String)] {
        final class Bag: @unchecked Sendable {
            private var items: [(String, String)] = []
            private let lock = NSLock()
            func add(_ name: String, _ type: String) {
                lock.withLock {
                    guard !items.contains(where: { $0.0 == name && $0.1 == type }) else { return }
                    items.append((name, type))
                }
            }
            func all() -> [(String, String)] { lock.withLock { items } }
        }
        let bag = Bag()
        await discoverBonjourServices(
            timeout: timeout,
            onServiceFound: { name, type in bag.add(name, type) }
        )
        return bag.all().map { (name: $0.0, type: $0.1) }
    }

    /// Resolves a Bonjour service name to its IP address with an mDNS forward lookup.
    /// Normalizes the service name to a .local host name (spaces → hyphens, non-ASCII removed).
    /// Returns nil if the resolution fails or if the address is loopback (this machine).
    static func resolveServiceToIP(_ name: String) async -> String? {
        let hostname = serviceNameToLocalHostname(name) + ".local"
        guard !hostname.hasPrefix(".") else { return nil }
        return await offCooperativePool { resolveForward(hostname) }
    }

    /// Name published by the local DNS for an address, if any.
    static func reverseLookup(_ ip: String) async -> String? {
        await offCooperativePool {
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            guard inet_pton(AF_INET, ip, &address.sin_addr) == 1 else { return nil }
            var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let status = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    getnameinfo($0, socklen_t(MemoryLayout<sockaddr_in>.size), &name, socklen_t(name.count), nil, 0, NI_NAMEREQD)
                }
            }
            return status == 0 ? String(cString: name) : nil
        }
    }

    /// `getaddrinfo` and `getnameinfo` can block for several seconds:
    /// do not hold a Swift Concurrency thread.
    private static func offCooperativePool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(returning: work()) }
        }
    }

    /// Normalizes an mDNS service name to a valid DNS host name.
    /// E.g. "Freebox Server" → "Freebox-Server"
    /// E.g. "MacBook Pro Alex 🦔" → "MacBook-Pro-Alex"
    static func serviceNameToLocalHostname(_ name: String) -> String {
        let allowed = CharacterSet.letters.union(.decimalDigits).union(CharacterSet(charactersIn: " -"))
        let filtered = String(name.unicodeScalars.filter { allowed.contains($0) }.map { Character($0) })
        return filtered
            .components(separatedBy: " ")
            .filter { !$0.isEmpty }
            .joined(separator: "-")
    }

    /// Synchronous forward lookup: hostname.local → IPv4 through the system resolver (mDNS-aware).
    private static func resolveForward(_ hostname: String) -> String? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM

        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(hostname, nil, &hints, &res) == 0, let info = res else { return nil }
        defer { freeaddrinfo(res) }

        var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        var addr = sockaddr_in()
        memcpy(&addr, info.pointee.ai_addr, Int(info.pointee.ai_addrlen))
        inet_ntop(AF_INET, &addr.sin_addr, &ipBuf, socklen_t(INET_ADDRSTRLEN))

        let ip = String(cString: ipBuf)
        // Ignore loopback (this machine)
        return (ip.isEmpty || ip.hasPrefix("127.")) ? nil : ip
    }

    // MARK: - Bonjour / mDNS Discovery

    /// Discovers Bonjour services on the local network with NWBrowser.
    /// Calls onServiceFound(name, type) for each service found.
    static func discoverBonjourServices(
        timeout: TimeInterval = 5.0,
        onServiceFound: @escaping @Sendable (String, String) -> Void
    ) async {
        let serviceTypes = [
            "_http._tcp", "_ssh._tcp", "_smb._tcp",
            "_printer._tcp", "_ipp._tcp", "_airplay._tcp",
            "_raop._tcp", "_homekit._tcp"
        ]

        await withTaskGroup(of: Void.self) { group in
            for serviceType in serviceTypes {
                group.addTask {
                    await Self.browseSingleService(
                        type: serviceType,
                        timeout: timeout,
                        onServiceFound: onServiceFound
                    )
                }
            }
        }
    }

    /// Browses a single Bonjour service type until the timeout.
    private static func browseSingleService(
        type: String,
        timeout: TimeInterval,
        onServiceFound: @escaping @Sendable (String, String) -> Void
    ) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let descriptor = NWBrowser.Descriptor.bonjour(type: type, domain: "local.")
            let browser = NWBrowser(for: descriptor, using: .tcp)

            browser.browseResultsChangedHandler = { results, _ in
                for result in results {
                    if case .service(let name, let type, _, _) = result.endpoint {
                        onServiceFound(name, type)
                    }
                }
            }

            browser.start(queue: .global(qos: .userInitiated))

            // Stop after the timeout
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                browser.cancel()
                continuation.resume()
            }
        }
    }
}
