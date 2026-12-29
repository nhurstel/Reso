import SwiftUI

// MARK: - MonitoringDashboardView
// Mesures en temps réel : un tableau, puis les courbes de la période.

struct MonitoringDashboardView: View {
    private enum Period: CaseIterable {
        case oneMinute, fiveMinutes

        var title: String { self == .oneMinute ? "60 s" : "5 min" }
        var interval: TimeInterval { self == .oneMinute ? 60 : 300 }
    }

    @EnvironmentObject var monitoringService: MonitoringService
    @EnvironmentObject var networkService: NetworkService
    @State private var selectedInterfaceName: String?
    @State private var period = Period.oneMinute

    /// Relue à chaque accès : la passerelle peut changer pendant que la vue est ouverte.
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
                    EmptyState(message: "Première mesure en cours")
                } else {
                    EmptyState(
                        message: activeInterfaces.isEmpty ? "Aucune interface active" : "Supervision arrêtée",
                        detail: activeInterfaces.isEmpty
                            ? "Connecter une interface réseau, puis démarrer la supervision."
                            : "Démarrer la supervision pour mesurer le débit, la latence, la gigue, les pertes et la résolution DNS.")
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

    // MARK: - En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader("Supervision") {
                if hasMeasures {
                    if !isLost { alerts }
                    Text("Qualité : \(stats.qualityScore) sur 100")
                        .monospacedDigit()
                        .foregroundStyle(isLost ? DashboardTheme.secondary : DashboardTheme.ink)
                        .help("Score calculé sur la latence (40 points), la gigue (25 points) et la perte de paquets (35 points)")
                }
            }
            HStack(alignment: .fieldLine, spacing: 14) {
                SelectMenu(
                    label: "Interface",
                    options: (selectedInterface == nil ? [nil] : []) + activeInterfaces.map { Optional($0.bsdName) },
                    selection: $selectedInterfaceName,
                    title: interfaceTitle)
                .disabled(monitoringService.isMonitoring || activeInterfaces.isEmpty)
                // État durable, pas une action en cours : le bouton propose l'état inverse.
                if monitoringService.isMonitoring {
                    Button("Arrêter la supervision", action: monitoringService.stop).buttonStyle(.framed)
                } else {
                    Button("Démarrer la supervision", action: start)
                        .buttonStyle(.prominent)
                        .disabled(selectedInterface == nil)
                }
                Spacer()
                if hasMeasures {
                    TabLinks(label: "Période affichée", options: Period.allCases, selection: $period, title: \.title)
                }
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.bottom, 12)
        }
    }

    private func interfaceTitle(_ name: String?) -> String {
        guard let name else { return "Sélectionner une interface" }
        return activeInterfaces.first { $0.bsdName == name }?.displayName ?? name
    }

    /// État le plus grave du tableau, avec les mesures concernées.
    private var alerts: some View {
        let levels = [
            ("latence", MeasureLevel.latency(stats.avgLatency)),
            ("gigue", MeasureLevel.jitter(stats.avgJitter)),
            ("perte de paquets", MeasureLevel.packetLoss(stats.packetLoss))
        ]
        let worst = levels.map(\.1).min() ?? .empty
        guard worst.isEmphasized else { return StatusLabel(.normal, "Aucune alerte") }
        let names = levels.filter { $0.1 == worst }.map(\.0).joined(separator: ", ")
        return StatusLabel(worst, "\(MeasureLevel.name(worst)) : \(names)")
    }

    private func start() {
        guard let interface = selectedInterface else { return }
        monitoringService.start(interface: interface.bsdName, gateway: interface.gateway)
    }

    // MARK: - Mesures

    private static let nameColumn = Column()
    private static let stateColumn = Column(width: 124)
    private static let valueColumn = Column(width: 92, alignment: .trailing)

    /// L'ordre des lignes est fixe : une mesure se retrouve toujours au même endroit.
    private var measures: some View {
        let dns = samples.compactMap(\.dnsResolutionTime)
        let jitters = samples.compactMap(\.jitter)
        let received = samples.filter(\.isReceived)
        let last = samples.last.flatMap { $0.isReceived ? $0 : nil }
        return VStack(spacing: 0) {
            TableHeader {
                Text("Mesure").column(Self.nameColumn)
                Text("État moyen").column(Self.stateColumn)
                Text("Dernière").column(Self.valueColumn)
                Text("Moyenne").column(Self.valueColumn)
                Text("Minimum").column(Self.valueColumn)
                Text("Maximum").column(Self.valueColumn)
            }
            measure(
                "Débit entrant", now: throughput(last?.throughputIn),
                average: throughput(received.isEmpty ? nil : stats.avgThroughputIn),
                minimum: throughput(received.map(\.throughputIn).min()),
                maximum: throughput(received.map(\.throughputIn).max()))
            measure(
                "Débit sortant", now: throughput(last?.throughputOut),
                average: throughput(received.isEmpty ? nil : stats.avgThroughputOut),
                minimum: throughput(received.map(\.throughputOut).min()),
                maximum: throughput(received.map(\.throughputOut).max()))
            measure(
                "Latence", level: MeasureLevel.latency(stats.avgLatency),
                now: latency(monitoringService.currentLatency), average: latency(stats.avgLatency),
                minimum: latency(stats.minLatency), maximum: latency(stats.maxLatency),
                help: "Durée aller-retour d’un ping. Alerte à partir de 20 ms, critique à partir de 100 ms.")
            measure(
                "Gigue", level: MeasureLevel.jitter(stats.avgJitter),
                now: latency(monitoringService.currentJitter), average: latency(stats.avgJitter),
                minimum: latency(jitters.min()), maximum: latency(jitters.max()),
                help: "Variation de la latence entre deux pings. Alerte à partir de 5 ms, critique à partir de 20 ms.")
            measure(
                "Perte de paquets", level: MeasureLevel.packetLoss(stats.packetLoss),
                average: Measure.text(stats.packetLoss * 100, digits: 1, unit: "%"),
                help: "Part des pings sans réponse sur la période. Alerte à partir de 1 %, critique à partir de 5 %.")
            measure(
                "Résolution DNS", now: latency(samples.last?.dnsResolutionTime),
                average: latency(dns.isEmpty ? nil : dns.reduce(0, +) / Double(dns.count)),
                minimum: latency(dns.min()), maximum: latency(dns.max()),
                help: "Durée de résolution du nom apple.com")
        }
    }

    /// Connexion perdue : les états restent figés, en texte secondaire. Le bandeau porte l'alerte.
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
            [level.map(MeasureLevel.name), now == Measure.absent ? nil : "dernière mesure \(now)", "moyenne \(average)"]
                .compactMap { $0 }.joined(separator: ", "))
    }

    private func throughput(_ value: Double?) -> String {
        value.map(MonitoringSample.formatThroughput) ?? Measure.absent
    }

    private func latency(_ value: Double?) -> String { MonitoringSample.formatLatency(value) }

    // MARK: - Session

    private var session: some View {
        HStack(spacing: DashboardTheme.linkSpacing) {
            Text("Cible du ping : \(monitoringService.pingTargetLabel)")
            Text("Reçu : \(MonitoringSample.formatDataVolume(stats.totalBytesIn))")
            Text("Envoyé : \(MonitoringSample.formatDataVolume(stats.totalBytesOut))")
            Spacer()
            Text("Durée : \(Measure.duration(monitoringService.uptime))")
        }
        .caption()
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, DashboardTheme.margin)
        .padding(.vertical, 8)
    }

    // MARK: - Courbes

    private var charts: some View {
        VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) {
            TimeChart(
                title: "Débit", samples: samples, window: period.interval,
                series: [
                    .init(name: "Entrant", isMain: true, value: { $0.isReceived ? $0.throughputIn : nil }),
                    .init(name: "Sortant", value: { $0.isReceived ? $0.throughputOut : nil })
                ],
                format: { throughput($0) })
            TimeChart(
                title: "Latence et gigue", samples: samples, window: period.interval,
                series: [
                    .init(name: "Latence", isMain: true, value: { $0.latency }),
                    .init(name: "Gigue", value: { $0.jitter })
                ],
                thresholds: [
                    .init(name: "Seuil d’alerte", value: MeasureLevel.latencyAlert),
                    .init(name: "Seuil critique", value: MeasureLevel.latencyCritical)
                ],
                format: { latency($0) })
            TimeChart(
                title: "Résolution DNS", samples: samples, window: period.interval,
                series: [.init(name: "Résolution", isMain: true, value: { $0.dnsResolutionTime })],
                height: 100, format: { latency($0) })
        }
        .padding(DashboardTheme.margin)
    }
}

// MARK: - Connexion perdue

/// Bandeau en tête de l'écran : un seul message remplace les alertes de chaque mesure.
struct ConnectionLostBanner: View {
    let lastReception: Date

    var body: some View {
        NoticeBar(level: .lost, title: Self.message(lastReception)) {}
    }

    static func message(_ date: Date) -> String {
        "Connexion perdue. Dernière réception à \(Measure.time(date))."
    }
}
