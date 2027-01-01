import Foundation
import Combine

// MARK: - LANScannerViewModel
// Scans the local network: ping sweep, ARP, host name, Bonjour.

@MainActor
final class LANScannerViewModel: ObservableObject {

    // MARK: - State

    /// Selected BSD name; nil until the user chooses.
    @Published var selectedInterfaceName: String?
    /// Read at each access: a copy would keep the old address after a network change.
    var selectedInterface: NetworkInterface? {
        selectedInterfaceName.flatMap { networkService.interface(named: $0) } ?? networkService.suggestedInterface
    }
    @Published var hosts: [LANHost] = []
    @Published var isScanning: Bool = false
    @Published var scanProgress: Double = 0         // 0.0 to 1.0
    @Published var scannedCount: Int = 0
    @Published var totalCount: Int = 0
    @Published var scanDuration: TimeInterval = 0
    @Published var errorMessage: String?
    @Published var sortOrder: SortOrder = .byIP

    // MARK: - Sort

    enum SortOrder {
        case byIP, byHostname, byResponseTime
    }

    // MARK: - WoL

    @Published var wolMessage: String?
    /// Stays visible until it is dismissed.
    @Published var wolError: String?

    // MARK: - Dependencies

    let networkService: NetworkService
    let wolStore: WoLStore
    private let scanner: LANScanner
    private var scanTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var wolMessageTask: Task<Void, Never>?
    private var accumulator = HostAccumulator()
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Init

    init(networkService: NetworkService, wolStore: WoLStore, scanner: LANScanner = .live) {
        self.networkService = networkService
        self.wolStore = wolStore
        self.scanner = scanner
        networkService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    // MARK: - Computed

    /// Active interfaces (loopback excluded).
    var activeInterfaces: [NetworkInterface] {
        networkService.interfaces.filter { $0.isActive && $0.type != .loopback }
    }

    /// Hosts in the chosen order (reachable ones only).
    var sortedHosts: [LANHost] {
        let reachable = hosts.filter { $0.isReachable }
        switch sortOrder {
        case .byIP:
            return reachable.sorted { Self.compareIPs($0.ipAddress, $1.ipAddress) }
        case .byHostname:
            return reachable.sorted { ($0.hostname ?? $0.ipAddress) < ($1.hostname ?? $1.ipAddress) }
        case .byResponseTime:
            return reachable.sorted { ($0.responseTime ?? .infinity) < ($1.responseTime ?? .infinity) }
        }
    }

    /// Display of the subnet range (e.g. "192.168.1.42/24").
    var subnetRangeDisplay: String {
        guard let iface = selectedInterface,
              let ip = iface.ipv4Address,
              let mask = iface.subnetMask else { return Measure.absent }
        let prefix = IPValidator.prefixLength(from: mask)
        return "\(ip)/\(prefix)"
    }

    /// True if the prefix is < /22 (too large to scan, more than 1,024 hosts).
    var isSubnetTooLarge: Bool {
        guard let iface = selectedInterface,
              let mask = iface.subnetMask else { return false }
        return IPValidator.prefixLength(from: mask) < 22
    }

    /// Number of reachable hosts.
    var reachableCount: Int {
        hosts.filter { $0.isReachable }.count
    }

    /// Formatted scan duration.
    var durationDisplay: String {
        guard scanDuration > 0 else { return Measure.absent }
        return Measure.text(scanDuration, digits: 1, unit: "s")
    }

    // MARK: - Actions

    /// Starts the full scan of the subnet (5 phases).
    func startScan() {
        guard !isScanning else { return }
        guard let iface = selectedInterface,
              let ip = iface.ipv4Address,
              let mask = iface.subnetMask else {
            errorMessage = String(localized: "Scan not possible: no active interface. Connect an interface, then try again.")
            return
        }

        let ips = LANScannerService.calculateIPRange(ip: ip, mask: mask)
        guard !ips.isEmpty else {
            errorMessage = String(localized: "Scan not possible: invalid or oversized subnet. Limit: /22, or 1,022 addresses.")
            return
        }

        // Reset
        hosts = []
        isScanning = true
        scanProgress = 0
        scannedCount = 0
        totalCount = ips.count
        scanDuration = 0
        errorMessage = nil

        let startTime = CFAbsoluteTimeGetCurrent()
        let interfaceName = iface.bsdName

        ResoLogger.scanner.info("Scan started: \(ips.count) hosts on \(interfaceName)")

        // Duration timer (updated every 200 ms)
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, self.isScanning else { break }
                self.scanDuration = CFAbsoluteTimeGetCurrent() - startTime
            }
        }

        scanTask = Task { [weak self, scanner] in
            guard let self else { return }

            // Phase 1: read the existing ARP table
            let arpEntries = await scanner.readARPTable(interfaceName)
            let macs = Dictionary(arpEntries.map { ($0.ip, $0.mac) }, uniquingKeysWith: { first, _ in first })

            // Phase 2: concurrent ping sweep, thread-safe accumulation (NSLock + O(1) dict),
            // single flush at the end of the phase. Avoids N SwiftUI re-renders and O(n) firstIndex
            // calls during the hot sweep.
            // onHostFound is called synchronously from each child task of the
            // withTaskGroup of pingSweep: all insertions are done when
            // pingSweep returns.
            let accumulator = HostAccumulator()
            self.accumulator = accumulator

            await scanner.pingSweep(
                ips,
                { ip, ms in
                    let host = LANHost(
                        ipAddress: ip,
                        hostname: nil,
                        macAddress: macs[ip],
                        responseTime: ms,
                        isReachable: true,
                        bonjourServices: [],
                        discoveredAt: Date()
                    )
                    accumulator.insert(host)
                },
                { [weak self] scanned, total in
                    Task { @MainActor [weak self] in
                        // The last pings of a stopped scan must not move the progress of the next one.
                        guard let self, self.isScanning, self.accumulator === accumulator else { return }
                        self.scannedCount = scanned
                        self.scanProgress = Double(scanned) / Double(total)
                    }
                }
            )

            // Scan stopped: stopScan() has already published the partial results.
            guard !Task.isCancelled else { return }

            // Single flush to @Published hosts (one SwiftUI re-render)
            self.hosts = accumulator.sortedHosts()

            // Phase 3: read the ARP table again (enriched by the pings)
            let updatedARP = await scanner.readARPTable(interfaceName)
            guard !Task.isCancelled else { return }
            for entry in updatedARP {
                if let index = self.hosts.firstIndex(where: { $0.ipAddress == entry.ip }), self.hosts[index].macAddress == nil {
                    self.hosts[index].macAddress = entry.mac
                }
            }

            // Names published by the local DNS (often the router), in batches to spare the resolver
            let addresses = self.hosts.map(\.ipAddress)
            async let bonjour = scanner.discoverServices()
            for start in stride(from: 0, to: addresses.count, by: 16) {
                guard !Task.isCancelled else { return }
                let names = await withTaskGroup(of: (String, String?).self) { group in
                    for ip in addresses[start..<min(start + 16, addresses.count)] {
                        group.addTask { (ip, await scanner.reverseLookup(ip)) }
                    }
                    var names: [String: String] = [:]
                    for await (ip, name) in group { names[ip] = name }
                    return names
                }
                guard !Task.isCancelled else { return }
                for index in self.hosts.indices where self.hosts[index].hostname == nil {
                    self.hosts[index].hostname = names[self.hosts[index].ipAddress]
                }
            }

            // Phase 4: Bonjour discovery + forward resolution (service name → IP through mDNS)
            // Strategy: "Freebox Server" → "Freebox-Server.local" → getaddrinfo → 192.168.1.254
            // More reliable than reverse PTR resolution (not configured on most networks).
            let services = await bonjour
            guard !Task.isCancelled else { return }
            await withTaskGroup(of: (ip: String, name: String, type: String)?.self) { group in
                for (name, type) in services {
                    group.addTask {
                        guard let ip = await scanner.resolveService(name) else { return nil }
                        return (ip: ip, name: name, type: type)
                    }
                }
                for await resolved in group {
                    guard let r = resolved, !Task.isCancelled else { continue }
                    if let idx = self.hosts.firstIndex(where: { $0.ipAddress == r.ip }) {
                        if self.hosts[idx].hostname == nil {
                            self.hosts[idx].hostname = r.name + ".local"
                        }
                        if !self.hosts[idx].bonjourServices.contains(r.type) {
                            self.hosts[idx].bonjourServices.append(r.type)
                        }
                    }
                }
            }

            // End of the scan
            guard !Task.isCancelled else { return }
            self.scanDuration = CFAbsoluteTimeGetCurrent() - startTime
            self.isScanning = false
            self.timerTask?.cancel()
            ResoLogger.scanner.info("Scan finished: \(self.reachableCount) hosts found in \(self.durationDisplay)")
        }
    }

    /// Stops the current scan.
    func stopScan() {
        guard isScanning else { return }
        scanTask?.cancel()
        if hosts.isEmpty { hosts = accumulator.sortedHosts() }
        timerTask?.cancel()
        scanTask = nil
        timerTask = nil
        isScanning = false
        ResoLogger.scanner.info("Scan cancelled by the user")
    }

    // MARK: - Wake-on-LAN

    func wakeHost(_ host: LANHost) {
        guard let mac = host.macAddress else { return }
        let broadcast = computeBroadcastAddress()
        do {
            try scanner.wake(mac, broadcast)
            showWoLSuccess(String(localized: "Wake packet sent to “\(host.displayName)”"))
        } catch {
            wolError = String(localized: "Wake failed: \(error.localizedDescription)")
        }
    }

    func wakeDevice(_ device: WoLDevice) {
        do {
            try scanner.wake(device.macAddress, device.broadcastAddress)
            wolStore.recordWake(device)
            showWoLSuccess(String(localized: "Wake packet sent to “\(device.name)”"))
        } catch {
            wolError = String(localized: "Wake failed: \(error.localizedDescription)")
        }
    }

    /// What was done, and the time. The message disappears by itself.
    private func showWoLSuccess(_ message: String) {
        wolError = nil
        wolMessage = String(localized: "\(message) at \(Measure.time(Date()))")
        wolMessageTask?.cancel()
        wolMessageTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { wolMessage = nil }
        }
    }

    func saveAsWoLDevice(_ host: LANHost) {
        guard let mac = host.macAddress else { return }
        let device = WoLDevice(
            name: host.displayName,
            macAddress: mac,
            ipAddress: host.ipAddress,
            broadcastAddress: computeBroadcastAddress()
        )
        wolStore.add(device)
        showWoLSuccess(String(localized: "Device “\(host.displayName)” saved"))
    }

    private func computeBroadcastAddress() -> String {
        guard let iface = selectedInterface,
              let ip = iface.ipv4Address,
              let mask = iface.subnetMask else {
            return "255.255.255.255"
        }
        let ipParts = ip.split(separator: ".").compactMap { UInt32($0) }
        let maskParts = mask.split(separator: ".").compactMap { UInt32($0) }
        guard ipParts.count == 4, maskParts.count == 4 else { return "255.255.255.255" }

        let broadcast = (0..<4).map { ipParts[$0] | (~maskParts[$0] & 0xFF) }
        return broadcast.map(String.init).joined(separator: ".")
    }

    // MARK: - Helpers

    /// Compares two IP addresses numerically, for sorting.
    private static func compareIPs(_ a: String, _ b: String) -> Bool {
        let aParts = a.split(separator: ".").compactMap { Int($0) }
        let bParts = b.split(separator: ".").compactMap { Int($0) }
        for i in 0..<min(aParts.count, bParts.count) {
            if aParts[i] != bParts[i] { return aParts[i] < bParts[i] }
        }
        return false
    }
}

// MARK: - HostAccumulator
// Thread-safe accumulator (NSLock) for the concurrent ping sweep.
// Replaces the firstIndex(where:) O(n) + N re-renders pattern with an O(1) dictionary
// and a single flush to @Published hosts after the sweep.
// onHostFound is called synchronously from the child tasks of the pingSweep
// TaskGroup: NSLock is enough, no actor needed.

private final class HostAccumulator: @unchecked Sendable {
    private var store: [String: LANHost] = [:]
    private let lock = NSLock()

    func insert(_ host: LANHost) {
        lock.withLock { store[host.ipAddress] = host }
    }

    func sortedHosts() -> [LANHost] {
        lock.withLock { store }.values.sorted { a, b in
            let aParts = a.ipAddress.split(separator: ".").compactMap { Int($0) }
            let bParts = b.ipAddress.split(separator: ".").compactMap { Int($0) }
            for i in 0..<min(aParts.count, bParts.count) {
                if aParts[i] != bParts[i] { return aParts[i] < bParts[i] }
            }
            return false
        }
    }
}
