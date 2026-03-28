import Foundation
import Darwin
import WidgetKit

// MARK: - MonitoringService
// Collecte des métriques réseau en temps réel : débit, latence, jitter, pertes, DNS.
// Utilise getifaddrs (AF_LINK) pour le débit et ping pour la latence.

@MainActor
final class MonitoringService: ObservableObject {

    // MARK: - Published

    @Published private(set) var samples: [MonitoringSample] = []
    @Published var isMonitoring: Bool = false
    @Published var monitoredInterface: String?     // BSD name (ex: "en0")
    @Published var monitoredGateway: String?
    @Published private(set) var startedAt: Date?

    // MARK: - Published — Fenêtres temporelles mémoïsées
    // Mis à jour une fois par collectSample() — évite les recalculs O(n) à chaque render SwiftUI.

    /// Dernières 60 secondes (mise à jour 1 Hz).
    @Published private(set) var samples60s: [MonitoringSample] = []

    /// Dernières 5 minutes (toutes les données).
    var samples5m: [MonitoringSample] { samples }

    // MARK: - Published — Statistiques agrégées mémoïsées
    // Calculées une fois par collectSample() au lieu d'être recalculées à chaque accès.

    /// Statistiques sur les 60 dernières secondes.
    @Published private(set) var stats60s: MonitoringStats = MonitoringStats.compute(from: [])

    /// Statistiques sur les 5 dernières minutes.
    @Published private(set) var stats5min: MonitoringStats = MonitoringStats.compute(from: [])

    // MARK: - Computed — Valeurs courantes

    var currentThroughputIn: Double {
        samples.last?.throughputIn ?? 0
    }

    var currentThroughputOut: Double {
        samples.last?.throughputOut ?? 0
    }

    var currentLatency: Double? {
        samples.last?.latency
    }

    var currentJitter: Double? {
        samples.last?.jitter
    }

    var currentPacketLoss: Double {
        samples.last?.packetLoss ?? 0
    }

    /// Hôte effectivement pingé : gateway si disponible, sinon 8.8.8.8.
    var pingTargetLabel: String {
        if let gw = monitoredGateway, !gw.isEmpty { return gw }
        return "8.8.8.8"
    }

    var uptime: TimeInterval {
        guard let start = startedAt else { return 0 }
        return Date().timeIntervalSince(start)
    }

    /// Statistiques agrégées pour la fenêtre courante.
    func stats(for window: [MonitoringSample]) -> MonitoringStats {
        MonitoringStats.compute(from: window)
    }

    // MARK: - Private

    private var monitorTask: Task<Void, Never>?
    private var widgetPublishTask: Task<Void, Never>?
    private var previousBytesIn: UInt64 = 0
    private var previousBytesOut: UInt64 = 0
    private var previousTimestamp: Date?
    private var previousLatency: Double?
    private var pingSuccessWindow: [Bool] = []
    private let maxSamples = 300     // 5 minutes à 1 sample/sec
    private var dnsHost: String = "apple.com"

    // MARK: - Control

    func start(interface: String, gateway: String?) {
        stop()
        monitoredInterface = interface
        monitoredGateway = gateway
        samples = []
        samples60s = []
        stats60s = MonitoringStats.compute(from: [])
        stats5min = MonitoringStats.compute(from: [])
        previousBytesIn = 0
        previousBytesOut = 0
        previousTimestamp = nil
        previousLatency = nil
        pingSuccessWindow = []
        isMonitoring = true
        startedAt = Date()

        // Lire les compteurs initiaux
        let initial = readInterfaceCounters(interface)
        previousBytesIn = initial.bytesIn
        previousBytesOut = initial.bytesOut
        previousTimestamp = Date()

        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                await self.collectSample()
            }
        }

        startWidgetPublisher()
        ResoLogger.network.info("Monitoring démarré sur \(interface)")
    }

    func stop() {
        monitorTask?.cancel()
        monitorTask = nil
        widgetPublishTask?.cancel()
        widgetPublishTask = nil
        isMonitoring = false
        if let iface = monitoredInterface {
            ResoLogger.network.info("Monitoring arrêté sur \(iface)")
        }
        startedAt = nil
    }

    // MARK: - Data collection

    private func collectSample() async {
        guard let interface = monitoredInterface else { return }
        let now = Date()

        // Throughput via getifaddrs
        let counters = readInterfaceCounters(interface)
        let elapsed = previousTimestamp.map { now.timeIntervalSince($0) } ?? 1.0

        let deltaIn = counters.bytesIn >= previousBytesIn
            ? counters.bytesIn - previousBytesIn
            : counters.bytesIn  // counter reset
        let deltaOut = counters.bytesOut >= previousBytesOut
            ? counters.bytesOut - previousBytesOut
            : counters.bytesOut

        let throughputIn = elapsed > 0 ? Double(deltaIn) / elapsed : 0
        let throughputOut = elapsed > 0 ? Double(deltaOut) / elapsed : 0

        previousBytesIn = counters.bytesIn
        previousBytesOut = counters.bytesOut
        previousTimestamp = now

        // Latence via ping + DNS resolution en parallèle (fallback 8.8.8.8 si pas de gateway)
        async let latencyResult = measureLatency(to: pingTargetLabel)
        async let dnsResult = measureDNSResolution()

        let latency = await latencyResult
        let dnsTime = await dnsResult

        // Jitter = variation absolue par rapport à la latence précédente
        var jitter: Double?
        if let lat = latency, let prev = previousLatency {
            jitter = abs(lat - prev)
        }
        previousLatency = latency

        // Packet loss rolling
        pingSuccessWindow.append(latency != nil)
        if pingSuccessWindow.count > 30 { pingSuccessWindow.removeFirst() }
        let loss = pingSuccessWindow.isEmpty ? 0.0
            : Double(pingSuccessWindow.filter { !$0 }.count) / Double(pingSuccessWindow.count)

        let sample = MonitoringSample(
            timestamp: now,
            bytesIn: counters.bytesIn,
            bytesOut: counters.bytesOut,
            throughputIn: throughputIn,
            throughputOut: throughputOut,
            latency: latency,
            jitter: jitter,
            packetLoss: loss,
            dnsResolutionTime: dnsTime
        )

        samples.append(sample)
        if samples.count > maxSamples {
            samples.removeFirst(samples.count - maxSamples)
        }

        // Mémoïsation : recalculer fenêtres et stats une fois par sample (1 Hz),
        // pas à chaque accès depuis SwiftUI.
        let cutoff = sample.timestamp.addingTimeInterval(-60)
        samples60s = samples.filter { $0.timestamp > cutoff }
        stats60s = MonitoringStats.compute(from: samples60s)
        stats5min = MonitoringStats.compute(from: samples)
    }

    // MARK: - Widget publisher (30s cadence, hors boucle critique)

    private func startWidgetPublisher() {
        widgetPublishTask?.cancel()
        widgetPublishTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.publishThroughputToWidget()
                try? await Task.sleep(for: .seconds(30))
                guard self != nil else { return }
            }
        }
    }

    /// Construit les données widget sur MainActor, puis encode + persiste en background.
    private func publishThroughputToWidget() {
        // Lecture des samples sur MainActor (isolation garantie)
        let recent = samples60s.suffix(30)
        let widgetSamples = recent.map {
            WidgetData.ThroughputSample(
                timestamp: $0.timestamp,
                bytesIn: $0.throughputIn,
                bytesOut: $0.throughputOut
            )
        }
        let current = WidgetDataProvider.load()
        let updated = WidgetData(
            activeInterfaceName: current.activeInterfaceName,
            activeIP: current.activeIP,
            interfaceType: current.interfaceType,
            ssid: current.ssid,
            isConnected: current.isConnected,
            lastUpdated: Date(),
            throughputSamples: widgetSamples,
            favoriteProfiles: current.favoriteProfiles
        )

        // JSON encoding + UserDefaults + WidgetCenter hors MainActor
        Task.detached(priority: .background) { [updated] in
            do {
                let encoded = try JSONEncoder().encode(updated)
                UserDefaults(suiteName: WidgetDataProvider.suiteName)?.set(encoded, forKey: WidgetDataProvider.key)
                WidgetCenter.shared.reloadAllTimelines()
            } catch {
                ResoLogger.network.error("Widget publish failed: \(error)")
            }
        }
    }

    // MARK: - getifaddrs (AF_LINK byte counters)

    private struct InterfaceCounters {
        let bytesIn: UInt64
        let bytesOut: UInt64
    }

    private func readInterfaceCounters(_ interface: String) -> InterfaceCounters {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
            return InterfaceCounters(bytesIn: 0, bytesOut: 0)
        }
        defer { freeifaddrs(firstAddr) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let addr = cursor {
            let name = String(cString: addr.pointee.ifa_name)
            if name == interface, addr.pointee.ifa_addr.pointee.sa_family == UInt8(AF_LINK) {
                guard addr.pointee.ifa_data != nil else {
                    cursor = addr.pointee.ifa_next
                    continue
                }
                let data = unsafeBitCast(addr.pointee.ifa_data, to: UnsafeMutablePointer<if_data>.self)
                return InterfaceCounters(
                    bytesIn: UInt64(data.pointee.ifi_ibytes),
                    bytesOut: UInt64(data.pointee.ifi_obytes)
                )
            }
            cursor = addr.pointee.ifa_next
        }
        return InterfaceCounters(bytesIn: 0, bytesOut: 0)
    }

    // MARK: - Ping latency

    private func measureLatency(to host: String) async -> Double? {
        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/sbin/ping")
            process.arguments = ["-c", "1", "-t", "1", host]

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice

            do {
                try process.run()
            } catch {
                continuation.resume(returning: nil)
                return
            }

            process.terminationHandler = { _ in
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8) ?? ""

                // Parse "time=X.XXX ms"
                if let range = output.range(of: "time=") {
                    let after = output[range.upperBound...]
                    let numStr = after.prefix(while: { $0.isNumber || $0 == "." })
                    if let ms = Double(numStr) {
                        continuation.resume(returning: ms)
                        return
                    }
                }
                continuation.resume(returning: nil)
            }
        }
    }

    // MARK: - DNS Resolution Time

    private func measureDNSResolution() async -> Double? {
        await withCheckedContinuation { continuation in
            let start = CFAbsoluteTimeGetCurrent()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/host")
            process.arguments = ["-W", "2", dnsHost]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice

            do {
                try process.run()
            } catch {
                continuation.resume(returning: nil)
                return
            }

            process.terminationHandler = { proc in
                let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000 // ms
                if proc.terminationStatus == 0 {
                    continuation.resume(returning: elapsed)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
