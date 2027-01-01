import Foundation

// Collects network metrics live: throughput, latency, jitter, loss, DNS.
// Measurements go through MonitoringProbe, which tests can replace.

// MARK: - MonitoringProbe

/// Measurements taken at each sample.
struct MonitoringProbe: Sendable {
    var counters: @Sendable (_ interface: String) -> InterfaceCounters?
    /// Round trip in ms; nil without a response.
    var latency: @Sendable (_ host: String) async -> Double?
    /// DNS resolution time in ms; nil without a response.
    var dnsTime: @Sendable () async -> Double?

    static let live = MonitoringProbe(
        counters: { InterfaceCounters.read($0) },
        latency: { host in
            let output = try? await ProcessRunner.run("/sbin/ping", ["-n", "-c", "1", "-t", "1", host], timeout: 3)
            return output.flatMap { parsePing($0.stdout) }
        },
        dnsTime: {
            // `dig` measures the query alone; timing a process would add its launch.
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
    @Published private(set) var monitoredInterface: String?     // BSD name (e.g. "en0")
    @Published private(set) var monitoredGateway: String?
    @Published private(set) var startedAt: Date?
    /// Connection lost: time of the last data received. Nil while the connection is up.
    @Published private(set) var lostSince: Date?

    // MARK: - Published: memoized time windows
    // Updated once per collectSample(): avoids O(n) recomputation at each SwiftUI render.

    /// Last 60 seconds (updated at 1 Hz).
    @Published private(set) var samples60s: [MonitoringSample] = []

    /// Last 5 minutes (all the data).
    var samples5m: [MonitoringSample] { samples }

    // MARK: - Published: memoized aggregated statistics
    // Computed once per collectSample() instead of at each access.

    /// Statistics over the last 60 seconds.
    @Published private(set) var stats60s: MonitoringStats = MonitoringStats.compute(from: [])

    /// Statistics over the last 5 minutes.
    @Published private(set) var stats5min: MonitoringStats = MonitoringStats.compute(from: [])

    // MARK: - Computed: current values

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

    /// Host actually pinged: the gateway if available, otherwise 8.8.8.8.
    var pingTargetLabel: String {
        if let gw = monitoredGateway, !gw.isEmpty { return gw }
        return "8.8.8.8"
    }

    var uptime: TimeInterval {
        guard let start = startedAt else { return 0 }
        return Date().timeIntervalSince(start)
    }

    /// Aggregated statistics for the current window.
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
    private let maxSamples = 300     // 5 minutes at 1 sample/s
    /// Last data received, or start of the session.
    private var lastReception = Date()
    private var missedSamples = 0
    /// The connection is lost after three periods without reception.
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
                // Fixed deadline: the duration of the measurements does not slow the pace.
                next = max(next + interval, clock.now)
            }
        }

        ResoLogger.network.info("Monitoring started on \(interface)")
    }

    func stop() {
        monitorTask?.cancel()
        monitorTask = nil
        isMonitoring = false
        if let iface = monitoredInterface {
            ResoLogger.network.info("Monitoring stopped on \(iface)")
        }
        startedAt = nil
        lostSince = nil
    }

    /// Interface missing, or no response and no incoming byte: nothing was received.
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
        // Stopped or interface changed during the measurement: it no longer concerns this session.
        guard !Task.isCancelled else { return }

        // Jitter = absolute change from the previous latency
        var jitter: Double?
        if let lat = latency, let prev = previousLatency {
            jitter = abs(lat - prev)
        }
        previousLatency = latency

        // Rolling packet loss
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

        // Memoization: recompute windows and stats once per sample (1 Hz),
        // not at each access from SwiftUI.
        let cutoff = sample.timestamp.addingTimeInterval(-60)
        samples60s = samples.filter { $0.timestamp > cutoff }
        stats60s = MonitoringStats.compute(from: samples60s)
        stats5min = MonitoringStats.compute(from: samples)
    }
}
