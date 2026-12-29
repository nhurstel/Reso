import Foundation
import Combine

// MARK: - LANScannerViewModel
// Gère le scan du réseau local : ping sweep, ARP, hostname, Bonjour.

@MainActor
final class LANScannerViewModel: ObservableObject {

    // MARK: - State

    /// Nom BSD choisi ; nil tant que l'utilisateur n'a rien choisi.
    @Published var selectedInterfaceName: String?
    /// Relue à chaque accès : une copie garderait l'ancienne adresse après un changement de réseau.
    var selectedInterface: NetworkInterface? {
        selectedInterfaceName.flatMap { networkService.interface(named: $0) } ?? networkService.suggestedInterface
    }
    @Published var hosts: [LANHost] = []
    @Published var isScanning: Bool = false
    @Published var scanProgress: Double = 0         // 0.0 à 1.0
    @Published var scannedCount: Int = 0
    @Published var totalCount: Int = 0
    @Published var scanDuration: TimeInterval = 0
    @Published var errorMessage: String?
    @Published var sortOrder: SortOrder = .byIP

    // MARK: - Sort

    enum SortOrder: String, CaseIterable, Identifiable {
        case byIP = "Adresse IP"
        case byHostname = "Nom d’hôte"
        case byResponseTime = "Latence"

        var id: String { rawValue }
    }

    // MARK: - WoL

    @Published var wolMessage: String?
    /// Reste affiché jusqu'à sa fermeture.
    @Published var wolError: String?

    // MARK: - Dependencies

    let networkService: NetworkService
    let wolStore: WoLStore
    private var scanTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var wolMessageTask: Task<Void, Never>?
    private var accumulator = HostAccumulator()
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Init

    init(networkService: NetworkService, wolStore: WoLStore) {
        self.networkService = networkService
        self.wolStore = wolStore
        networkService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    // MARK: - Computed

    /// Interfaces actives (excluant loopback).
    var activeInterfaces: [NetworkInterface] {
        networkService.interfaces.filter { $0.isActive && $0.type != .loopback }
    }

    /// Hôtes triés selon l'ordre choisi (uniquement les joignables).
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

    /// Affichage de la plage de sous-réseau (ex: "192.168.1.42/24").
    var subnetRangeDisplay: String {
        guard let iface = selectedInterface,
              let ip = iface.ipv4Address,
              let mask = iface.subnetMask else { return Measure.absent }
        let prefix = IPValidator.prefixLength(from: mask)
        return "\(ip)/\(prefix)"
    }

    /// Vrai si le préfixe est < /22 (trop grand pour être scanné — dépasse 1 024 hôtes).
    var isSubnetTooLarge: Bool {
        guard let iface = selectedInterface,
              let mask = iface.subnetMask else { return false }
        return IPValidator.prefixLength(from: mask) < 22
    }

    /// Nombre d'hôtes joignables.
    var reachableCount: Int {
        hosts.filter { $0.isReachable }.count
    }

    /// Durée du scan formatée.
    var durationDisplay: String {
        guard scanDuration > 0 else { return Measure.absent }
        return Measure.text(scanDuration, digits: 1, unit: "s")
    }

    // MARK: - Actions

    /// Lance le scan complet du sous-réseau (5 phases).
    func startScan() {
        guard !isScanning else { return }
        guard let iface = selectedInterface,
              let ip = iface.ipv4Address,
              let mask = iface.subnetMask else {
            errorMessage = "Analyse impossible : aucune interface active. Connecter une interface, puis recommencer."
            return
        }

        let ips = LANScannerService.calculateIPRange(ip: ip, mask: mask)
        guard !ips.isEmpty else {
            errorMessage = "Analyse impossible : sous-réseau invalide ou trop étendu. Limite : /22, soit 1 022 adresses."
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

        ResoLogger.scanner.info("Scan démarré : \(ips.count) hôtes sur \(interfaceName)")

        // Timer de durée (mise à jour toutes les 200ms)
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, self.isScanning else { break }
                self.scanDuration = CFAbsoluteTimeGetCurrent() - startTime
            }
        }

        scanTask = Task { [weak self] in
            guard let self else { return }

            // Phase 1 : Lecture ARP préexistante
            let arpEntries = await LANScannerService.readARPTable(interface: interfaceName)
            let macs = Dictionary(arpEntries.map { ($0.ip, $0.mac) }, uniquingKeysWith: { first, _ in first })

            // Phase 2 : Ping sweep concurrent — accumulation thread-safe (NSLock + dict O(1)),
            // flush unique en fin de phase. Évite N re-renders SwiftUI et les O(n) firstIndex
            // pendant le sweep chaud.
            // onHostFound est appelé de manière synchrone depuis chaque child task du
            // withTaskGroup de pingSweep — toutes les insertions sont terminées quand
            // pingSweep retourne.
            let accumulator = HostAccumulator()
            self.accumulator = accumulator

            await LANScannerService.pingSweep(
                ips: ips,
                concurrency: 50,
                onHostFound: { ip, ms in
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
                onProgress: { [weak self] scanned, total in
                    Task { @MainActor [weak self] in
                        guard let self, self.isScanning else { return }
                        self.scannedCount = scanned
                        self.scanProgress = Double(scanned) / Double(total)
                    }
                }
            )

            // Scan arrêté : stopScan() a déjà publié les résultats partiels.
            guard !Task.isCancelled else { return }

            // Flush unique vers @Published hosts (un seul re-render SwiftUI)
            self.hosts = accumulator.sortedHosts()

            // Phase 3 : Relire la table ARP (enrichie par les pings)
            let updatedARP = await LANScannerService.readARPTable(interface: interfaceName)
            guard !Task.isCancelled else { return }
            for entry in updatedARP {
                if let index = self.hosts.firstIndex(where: { $0.ipAddress == entry.ip }), self.hosts[index].macAddress == nil {
                    self.hosts[index].macAddress = entry.mac
                }
            }

            // Noms publiés par le DNS local (souvent la box), par lots pour ménager le résolveur
            let addresses = self.hosts.map(\.ipAddress)
            async let bonjour = LANScannerService.discoverBonjourServiceNames(timeout: 5.0)
            for start in stride(from: 0, to: addresses.count, by: 16) {
                guard !Task.isCancelled else { return }
                let names = await withTaskGroup(of: (String, String?).self) { group in
                    for ip in addresses[start..<min(start + 16, addresses.count)] {
                        group.addTask { (ip, await LANScannerService.reverseLookup(ip)) }
                    }
                    return await group.reduce(into: [String: String]()) { $0[$1.0] = $1.1 }
                }
                guard !Task.isCancelled else { return }
                for index in self.hosts.indices where self.hosts[index].hostname == nil {
                    self.hosts[index].hostname = names[self.hosts[index].ipAddress]
                }
            }

            // Phase 4 : Bonjour — découverte + résolution forward (nom de service → IP via mDNS)
            // Stratégie : "Freebox Server" → "Freebox-Server.local" → getaddrinfo → 192.168.1.254
            // Plus fiable que la résolution inverse PTR (non configurée sur la plupart des réseaux).
            let services = await bonjour
            guard !Task.isCancelled else { return }
            await withTaskGroup(of: (ip: String, name: String, type: String)?.self) { group in
                for (name, type) in services {
                    group.addTask {
                        guard let ip = await LANScannerService.resolveServiceToIP(name) else { return nil }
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

            // Fin du scan
            guard !Task.isCancelled else { return }
            self.scanDuration = CFAbsoluteTimeGetCurrent() - startTime
            self.isScanning = false
            self.timerTask?.cancel()
            ResoLogger.scanner.info("Scan terminé : \(self.reachableCount) hôtes trouvés en \(self.durationDisplay)")
        }
    }

    /// Arrête le scan en cours.
    func stopScan() {
        guard isScanning else { return }
        scanTask?.cancel()
        if hosts.isEmpty { hosts = accumulator.sortedHosts() }
        timerTask?.cancel()
        scanTask = nil
        timerTask = nil
        isScanning = false
        ResoLogger.scanner.info("Scan annulé par l'utilisateur")
    }

    // MARK: - Wake-on-LAN

    func wakeHost(_ host: LANHost) {
        guard let mac = host.macAddress else { return }
        let broadcast = computeBroadcastAddress()
        do {
            try WoLService.wake(macAddress: mac, broadcastAddress: broadcast)
            showWoLSuccess("Paquet de réveil de « \(host.displayName) » envoyé")
        } catch {
            wolError = "Réveil impossible : \(error.localizedDescription)"
        }
    }

    func wakeDevice(_ device: WoLDevice) {
        do {
            try WoLService.wake(macAddress: device.macAddress, broadcastAddress: device.broadcastAddress)
            wolStore.recordWake(device)
            showWoLSuccess("Paquet de réveil de « \(device.name) » envoyé")
        } catch {
            wolError = "Réveil impossible : \(error.localizedDescription)"
        }
    }

    /// Ce qui est fait, et l'heure. Le message s'efface seul.
    private func showWoLSuccess(_ message: String) {
        wolError = nil
        wolMessage = "\(message) à \(Measure.time(Date()))"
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
        showWoLSuccess("Équipement « \(host.displayName) » enregistré")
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

    /// Compare deux adresses IP numériquement pour le tri.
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
// Accumulateur thread-safe (NSLock) pour le ping sweep concurrent.
// Remplace le pattern firstIndex(where:) O(n) + N re-renders par un dictionnaire O(1)
// et un flush unique vers @Published hosts après la fin du sweep.
// onHostFound est appelé de façon synchrone depuis les child tasks du TaskGroup de
// pingSweep — NSLock suffit, pas besoin d'actor.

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
