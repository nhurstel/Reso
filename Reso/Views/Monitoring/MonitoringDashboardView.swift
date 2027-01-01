import SwiftUI

// MARK: - MonitoringDashboardView
// Live measurements: a table, then the curves of the period.

struct MonitoringDashboardView: View {
    private enum Period: CaseIterable {
        case oneMinute, fiveMinutes

        var title: String { self == .oneMinute ? String(localized: "60 s") : String(localized: "5 min") }
        var interval: TimeInterval { self == .oneMinute ? 60 : 300 }
    }

    @EnvironmentObject var monitoringService: MonitoringService
    @EnvironmentObject var networkService: NetworkService
    @State private var selectedInterfaceName: String?
    @State private var period = Period.oneMinute

    /// Read at each access: the gateway may change while the view is open.
    private var selectedInterface: NetworkInterface? {
        activeInterfaces.first { $0.bsdName == selectedInterfaceName }
    }

    private var activeInterfaces: [NetworkInterface] {
        networkService.interfaces.filter { $0.isActive && $0.type != .loopback }
    }

    private var samples: [MonitoringSample] {
        period == .oneMinute ? monitoringService.samples60s : monitoringService.samples5m
    }

    private var stats: MonitoringStats {
        period == .oneMinute ? monitoringService.stats60s : monitoringService.stats5min
    }

    private var hasMeasures: Bool { monitoringService.isMonitoring && !monitoringService.samples.isEmpty }
    private var isLost: Bool { monitoringService.lostSince != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let date = monitoringService.lostSince { ConnectionLostBanner(lastReception: date) }
            header
            if hasMeasures {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        measures
                        session
                        charts
                    }
                }
            } else {
                Rule()
                if monitoringService.isMonitoring {
                    EmptyState(message: String(localized: "First measurement in progress"))
                } else {
                    EmptyState(
                        message: activeInterfaces.isEmpty ? String(localized: "No active interface") : String(localized: "Monitoring stopped"),
                        detail: activeInterfaces.isEmpty
                            ? String(localized: "Connect a network interface, then start monitoring.")
                            : String(localized: "Start monitoring to measure throughput, latency, jitter, packet loss and DNS resolution."))
                }
            }
        }
        .onAppear {
            if selectedInterface == nil {
                selectedInterfaceName = monitoringService.monitoredInterface ?? networkService.suggestedInterface?.bsdName
            }
        }
        .onChange(of: monitoringService.lostSince) { date in
            if let date { Announcement.post(ConnectionLostBanner.message(date)) }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(String(localized: "Monitoring")) {
                if hasMeasures {
                    if !isLost { alerts }
                    Text("Quality: \(stats.qualityScore) of 100")
                        .monospacedDigit()
                        .foregroundStyle(isLost ? DashboardTheme.secondary : DashboardTheme.ink)
                        .help("Score based on latency (40 points), jitter (25 points) and packet loss (35 points)")
                }
            }
            HStack(alignment: .fieldLine, spacing: 14) {
                SelectMenu(
                    label: String(localized: "Interface"),
                    options: (selectedInterface == nil ? [nil] : []) + activeInterfaces.map { Optional($0.bsdName) },
                    selection: $selectedInterfaceName,
                    title: interfaceTitle)
                .disabled(monitoringService.isMonitoring || activeInterfaces.isEmpty)
                // Lasting state, not an action in progress: the button offers the opposite state.
                if monitoringService.isMonitoring {
                    Button("Stop Monitoring", action: monitoringService.stop).buttonStyle(.framed)
                } else {
                    Button("Start Monitoring", action: start)
                        .buttonStyle(.prominent)
                        .disabled(selectedInterface == nil)
                }
                Spacer()
                if hasMeasures {
                    TabLinks(label: String(localized: "Period shown"), options: Period.allCases, selection: $period, title: \.title)
                }
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.bottom, 12)
        }
    }

    private func interfaceTitle(_ name: String?) -> String {
        guard let name else { return String(localized: "Select an interface") }
        return activeInterfaces.first { $0.bsdName == name }?.displayName ?? name
    }

    /// Most serious state of the table, with the measurements concerned.
    private var alerts: some View {
        let levels = [
            (String(localized: "latency"), MeasureLevel.latency(stats.avgLatency)),
            (String(localized: "jitter"), MeasureLevel.jitter(stats.avgJitter)),
            (String(localized: "packet loss"), MeasureLevel.packetLoss(stats.packetLoss))
        ]
        let worst = levels.map(\.1).min() ?? .empty
        guard worst.isEmphasized else { return StatusLabel(.normal, String(localized: "No warnings")) }
        let names = levels.filter { $0.1 == worst }.map(\.0).joined(separator: ", ")
        return StatusLabel(worst, String(localized: "\(MeasureLevel.name(worst)): \(names)"))
    }

    private func start() {
        guard let interface = selectedInterface else { return }
        monitoringService.start(interface: interface.bsdName, gateway: interface.gateway)
    }

    // MARK: - Measurements

    private static let nameColumn = Column()
    private static let stateColumn = Column(width: 124)
    private static let valueColumn = Column(width: 92, alignment: .trailing)

    /// The order of the rows is fixed: a measurement is always in the same place.
    private var measures: some View {
        let dns = samples.compactMap(\.dnsResolutionTime)
        let jitters = samples.compactMap(\.jitter)
        let received = samples.filter(\.isReceived)
        let last = samples.last.flatMap { $0.isReceived ? $0 : nil }
        return VStack(spacing: 0) {
            TableHeader {
                Text("Measurement").column(Self.nameColumn)
                Text("Average state").column(Self.stateColumn)
                Text("Last").column(Self.valueColumn)
                Text("Average").column(Self.valueColumn)
                Text("Minimum").column(Self.valueColumn)
                Text("Maximum").column(Self.valueColumn)
            }
            measure(
                String(localized: "Incoming throughput"), now: throughput(last?.throughputIn),
                average: throughput(received.isEmpty ? nil : stats.avgThroughputIn),
                minimum: throughput(received.map(\.throughputIn).min()),
                maximum: throughput(received.map(\.throughputIn).max()))
            measure(
                String(localized: "Outgoing throughput"), now: throughput(last?.throughputOut),
                average: throughput(received.isEmpty ? nil : stats.avgThroughputOut),
                minimum: throughput(received.map(\.throughputOut).min()),
                maximum: throughput(received.map(\.throughputOut).max()))
            measure(
                String(localized: "Latency"), level: MeasureLevel.latency(stats.avgLatency),
                now: latency(monitoringService.currentLatency), average: latency(stats.avgLatency),
                minimum: latency(stats.minLatency), maximum: latency(stats.maxLatency),
                help: String(localized: "Round-trip time of a ping. Warning from 20 ms, critical from 100 ms."))
            measure(
                String(localized: "Jitter"), level: MeasureLevel.jitter(stats.avgJitter),
                now: latency(monitoringService.currentJitter), average: latency(stats.avgJitter),
                minimum: latency(jitters.min()), maximum: latency(jitters.max()),
                help: String(localized: "Variation in latency between two pings. Warning from 5 ms, critical from 20 ms."))
            measure(
                String(localized: "Packet loss"), level: MeasureLevel.packetLoss(stats.packetLoss),
                average: Measure.text(stats.packetLoss * 100, digits: 1, unit: "%"),
                help: String(localized: "Share of pings without a response over the period. Warning from 1%, critical from 5%."))
            measure(
                String(localized: "DNS resolution"), now: latency(samples.last?.dnsResolutionTime),
                average: latency(dns.isEmpty ? nil : dns.reduce(0, +) / Double(dns.count)),
                minimum: latency(dns.min()), maximum: latency(dns.max()),
                help: String(localized: "Time to resolve the name apple.com"))
        }
    }

    /// Connection lost: the states stay frozen, in secondary text. The notice carries the warning.
    private func measure(
        _ name: String, level: StatusLevel? = nil, now: String = Measure.absent, average: String,
        minimum: String = Measure.absent, maximum: String = Measure.absent, help: String = ""
    ) -> some View {
        let isCritical = level == .critical && !isLost
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).column(Self.nameColumn)
            Group {
                if let level {
                    StatusLabel(isLost ? .stale : level, MeasureLevel.name(level))
                } else {
                    Text(Measure.absent)
                }
            }
            .column(Self.stateColumn)
            ForEach(Array([now, average, minimum, maximum].enumerated()), id: \.offset) { _, value in
                Text(value).monospacedDigit().column(Self.valueColumn)
            }
        }
        .foregroundStyle(isLost ? DashboardTheme.secondary : (isCritical ? Support.critical : .page).ink)
        .modifier(RowStyle(isCritical: isCritical))
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(
            [level.map(MeasureLevel.name), now == Measure.absent ? nil : String(localized: "last measurement \(now)"), String(localized: "average \(average)")]
                .compactMap { $0 }.joined(separator: ", "))
    }

    private func throughput(_ value: Double?) -> String {
        value.map(MonitoringSample.formatThroughput) ?? Measure.absent
    }

    private func latency(_ value: Double?) -> String { MonitoringSample.formatLatency(value) }

    // MARK: - Session

    private var session: some View {
        HStack(spacing: DashboardTheme.linkSpacing) {
            Text("Ping target: \(monitoringService.pingTargetLabel)")
            Text("Received: \(MonitoringSample.formatDataVolume(stats.totalBytesIn))")
            Text("Sent: \(MonitoringSample.formatDataVolume(stats.totalBytesOut))")
            Spacer()
            Text("Duration: \(Measure.duration(monitoringService.uptime))")
        }
        .caption()
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, DashboardTheme.margin)
        .padding(.vertical, 8)
    }

    // MARK: - Curves

    private var charts: some View {
        VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) {
            TimeChart(
                title: String(localized: "Throughput"), samples: samples, window: period.interval,
                series: [
                    .init(name: String(localized: "In"), isMain: true, value: { $0.isReceived ? $0.throughputIn : nil }),
                    .init(name: String(localized: "Out"), value: { $0.isReceived ? $0.throughputOut : nil })
                ],
                format: { throughput($0) })
            TimeChart(
                title: String(localized: "Latency and jitter"), samples: samples, window: period.interval,
                series: [
                    .init(name: String(localized: "Latency"), isMain: true, value: { $0.latency }),
                    .init(name: String(localized: "Jitter"), value: { $0.jitter })
                ],
                thresholds: [
                    .init(name: String(localized: "Warning threshold"), value: MeasureLevel.latencyAlert),
                    .init(name: String(localized: "Critical threshold"), value: MeasureLevel.latencyCritical)
                ],
                format: { latency($0) })
            TimeChart(
                title: String(localized: "DNS resolution"), samples: samples, window: period.interval,
                series: [.init(name: String(localized: "Resolution"), isMain: true, value: { $0.dnsResolutionTime })],
                height: 100, format: { latency($0) })
        }
        .padding(DashboardTheme.margin)
    }
}

// MARK: - Connection lost

/// Notice at the top of the screen: a single message replaces the warnings of each measurement.
struct ConnectionLostBanner: View {
    let lastReception: Date

    var body: some View {
        NoticeBar(level: .lost, title: Self.message(lastReception)) {}
    }

    static func message(_ date: Date) -> String {
        String(localized: "Connection lost. Last data received at \(Measure.time(date)).")
    }
}
