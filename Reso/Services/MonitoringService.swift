import Foundation

// Collecte des métriques réseau en temps réel : débit, latence, jitter, pertes, DNS.
// Les mesures passent par MonitoringProbe, remplaçable dans les tests.

// MARK: - MonitoringProbe

/// Mesures prises à chaque échantillon.
struct MonitoringProbe: Sendable {
    var counters: @Sendable (_ interface: String) -> InterfaceCounters?
    /// Aller-retour en ms ; nil sans réponse.
    var latency: @Sendable (_ host: String) async -> Double?
    /// Temps de résolution DNS en ms ; nil sans réponse.
    var dnsTime: @Sendable () async -> Double?

    static let live = MonitoringProbe(
        counters: { InterfaceCounters.read($0) },
        latency: { host in
            let output = try? await ProcessRunner.run("/sbin/ping", ["-n", "-c", "1", "-t", "1", host], timeout: 3)
            return output.flatMap { parsePing($0.stdout) }
        },
        dnsTime: {
            // `dig` mesure la requête seule ; chronométrer un processus ajouterait son lancement.
            let output = try? await ProcessRunner.run(
                "/usr/bin/dig", ["+tries=1", "+time=2", "+noall", "+stats", "apple.com"], timeout: 3)
            return output.flatMap { parseDig($0.stdout) }
        }
    )

    static func parsePing(_ output: String) -> Double? { number(after: "time=", in: output) }

    static func parseDig(_ output: String) -> Double? { number(after: "Query time: ", in: output) }

    private static func number(after marker: String, in text: String) -> Double? {
        guard let range = text.range(of: marker) else { return nil }
        return Double(text[range.upperBound...].prefix { $0.isNumber || $0 == "." })
    }
}

// MARK: - MonitoringService

@MainActor
final class MonitoringService: ObservableObject {

    // MARK: - Published

    @Published private(set) var samples: [MonitoringSample] = []
    @Published private(set) var isMonitoring = false
    @Published private(set) var monitoredInterface: String?     // BSD name (ex: "en0")
    @Published private(set) var monitoredGateway: String?
    @Published private(set) var startedAt: Date?
    /// Connexion perdue : heure de la dernière donnée reçue. Nil si la connexion est en service.
    @Published private(set) var lostSince: Date?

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

    private let probe: MonitoringProbe
    private let interval: Duration
    private var monitorTask: Task<Void, Never>?
    private var meter = ThroughputMeter()
    private var previousLatency: Double?
    private var pingSuccessWindow: [Bool] = []
    private let maxSamples = 300     // 5 minutes à 1 sample/sec
    /// Dernière donnée reçue, ou début de la session.
    private var lastReception = Date()
    private var missedSamples = 0
    /// La connexion est perdue après trois périodes sans réception.
    static let missedBeforeLoss = 3

    init(probe: MonitoringProbe = .live, interval: Duration = .seconds(1)) {
        self.probe = probe
        self.interval = interval
    }

    // MARK: - Control

    func start(interface: String, gateway: String?) {
        stop()
        monitoredInterface = interface
        monitoredGateway = gateway
        samples = []
        samples60s = []
        stats60s = MonitoringStats.compute(from: [])
        stats5min = MonitoringStats.compute(from: [])
        previousLatency = nil
        pingSuccessWindow = []
        isMonitoring = true
        startedAt = Date()
        lastReception = Date()
        missedSamples = 0

        meter = ThroughputMeter()
        meter.record(probe.counters(interface), at: Date())

        monitorTask = Task { [weak self, interval] in
            let clock = ContinuousClock()
            var next = clock.now + interval
            while !Task.isCancelled {
                try? await clock.sleep(until: next)
                guard !Task.isCancelled, let self else { return }
                await self.collectSample()
                // Échéance fixe : la durée des mesures ne ralentit pas la cadence.
                next = max(next + interval, clock.now)
            }
        }

        ResoLogger.network.info("Monitoring démarré sur \(interface)")
    }

    func stop() {
        monitorTask?.cancel()
        monitorTask = nil
        isMonitoring = false
        if let iface = monitoredInterface {
            ResoLogger.network.info("Monitoring arrêté sur \(iface)")
        }
        startedAt = nil
        lostSince = nil
    }

    /// Interface absente, ou aucune réponse et aucun octet entrant : rien n'a été reçu.
    private func updateReception(_ isReceived: Bool, at date: Date) {
        if isReceived {
            lastReception = date
            missedSamples = 0
            if lostSince != nil { lostSince = nil }
        } else {
            missedSamples += 1
            if missedSamples >= Self.missedBeforeLoss, lostSince == nil { lostSince = lastReception }
        }
    }

    // MARK: - Data collection

    private func collectSample() async {
        guard let interface = monitoredInterface else { return }
        let now = Date()

        let counters = probe.counters(interface)
        let rate = meter.record(counters, at: now)

        async let latencyResult = probe.latency(pingTargetLabel)
        async let dnsResult = probe.dnsTime()
        let (latency, dnsTime) = await (latencyResult, dnsResult)
        // Arrêt ou changement d'interface pendant la mesure : elle ne concerne plus cette session.
        guard !Task.isCancelled else { return }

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

        let isReceived = counters != nil && (latency != nil || dnsTime != nil || rate.bytesIn > 0)
        updateReception(isReceived, at: now)

        let sample = MonitoringSample(
            timestamp: now,
            bytesIn: meter.totalIn,
            bytesOut: meter.totalOut,
            throughputIn: rate.bytesIn,
            throughputOut: rate.bytesOut,
            latency: latency,
            jitter: jitter,
            packetLoss: loss,
            dnsResolutionTime: dnsTime,
            isReceived: isReceived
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
}
