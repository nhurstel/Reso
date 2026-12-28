import SwiftUI

// MARK: - MonitoringDashboardView
// Dashboard complet du monitoring réseau avec graphes temps réel.

struct MonitoringDashboardView: View {
    @EnvironmentObject var monitoringService: MonitoringService
    @EnvironmentObject var networkService: NetworkService
    @State private var selectedInterfaceName: String?
    @State private var timeWindow: TimeWindowPicker.TimeWindow = .oneMinute

    /// Relue à chaque accès : la passerelle peut changer pendant que la vue est ouverte.
    private var selectedInterface: NetworkInterface? {
        activeInterfaces.first { $0.bsdName == selectedInterfaceName }
    }

    private var activeInterfaces: [NetworkInterface] {
        networkService.interfaces.filter { $0.isActive && $0.type != .loopback }
    }

    private var displayedSamples: [MonitoringSample] {
        switch timeWindow {
        case .oneMinute:    return monitoringService.samples60s
        case .fiveMinutes:  return monitoringService.samples5m
        }
    }

    /// Stats mémoïsées depuis MonitoringService — recalculées 1 Hz, pas à chaque render.
    private var displayedStats: MonitoringStats {
        switch timeWindow {
        case .oneMinute:    return monitoringService.stats60s
        case .fiveMinutes:  return monitoringService.stats5min
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            controlBar
            DashboardDivider()

            if monitoringService.isMonitoring && !monitoringService.samples.isEmpty {
                ScrollView {
                    VStack(spacing: DashboardTheme.componentSpacing) {
                        // Ligne 1 : Stats live + qualité
                        liveStatsRow

                        // Ligne 2 : Graphe débit principal
                        chartSection("Débit réseau", icon: "arrow.up.arrow.down") {
                            ThroughputChart(samples: displayedSamples, timeWindow: timeWindow.interval)
                        }

                        // Légende débit
                        throughputLegend

                        // Ligne 3 : Latence + Jitter côte à côte
                        HStack(spacing: DashboardTheme.componentSpacing) {
                            chartSection("Latence", icon: "clock", subtitle: "vers \(monitoringService.pingTargetLabel) (ms)") {
                                LatencyChart(samples: displayedSamples, timeWindow: timeWindow.interval)
                                chartColorLegend(items: [
                                    ("< 20 ms", DashboardTheme.success),
                                    ("< 100 ms", DashboardTheme.warning),
                                    ("≥ 100 ms", DashboardTheme.destructive)
                                ])
                            }
                            chartSection("Gigue (jitter)", icon: "waveform.path", subtitle: "variation entre pings (ms)") {
                                JitterChart(samples: displayedSamples, timeWindow: timeWindow.interval)
                                chartColorLegend(items: [
                                    ("< 5 ms", DashboardTheme.success),
                                    ("< 20 ms", DashboardTheme.warning),
                                    ("≥ 20 ms", DashboardTheme.destructive)
                                ])
                            }
                        }

                        // Ligne 4 : DNS + Packet loss + Qualité
                        HStack(spacing: DashboardTheme.componentSpacing) {
                            chartSection("Résolution DNS", icon: "globe", subtitle: "apple.com (ms)") {
                                DNSChart(samples: displayedSamples, timeWindow: timeWindow.interval)
                                chartColorLegend(items: [("Temps résolution DNS", DashboardTheme.chartBlue)])
                            }

                            // Panneau fiabilité
                            VStack(alignment: .leading, spacing: 8) {
                                sectionHeader("Fiabilité", icon: "checkmark.shield")

                                VStack(spacing: 12) {
                                    HStack(spacing: 20) {
                                        QualityGauge(score: displayedStats.qualityScore)
                                            .help("Score 0-100 calculé sur : latence (40 pts), jitter (25 pts), perte de paquets (35 pts)")
                                        PacketLossIndicator(loss: monitoringService.currentPacketLoss)
                                            .help("Pourcentage de pings sans réponse vers \(monitoringService.pingTargetLabel) sur les 30 derniers échantillons")
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .frame(height: 140)
                                .glassCard(padding: 16)
                            }
                            .frame(maxWidth: 280)
                        }

                        // Ligne 5 : Statistiques détaillées
                        detailedStatsSection
                    }
                    .padding(DashboardTheme.contentPadding)
                }
            } else if monitoringService.isMonitoring {
                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Collecte des données en cours…")
                        .foregroundStyle(DashboardTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                PlaceholderView(
                    title: "Monitoring réseau",
                    icon: "chart.xyaxis.line",
                    description: selectedInterface == nil
                        ? "Choisissez une interface dans le sélecteur ci-dessus pour activer le monitoring."
                        : "Lancez le monitoring pour visualiser débit, latence, jitter, DNS et perte de paquets en temps réel.",
                    actionLabel: selectedInterface != nil ? "Démarrer" : nil,
                    action: selectedInterface != nil ? { startMonitoring() } : nil
                )
            }
        }
        .background(DashboardTheme.background)
        .onAppear {
            if selectedInterface == nil {
                selectedInterfaceName = monitoringService.monitoredInterface ?? networkService.primaryInterface?.bsdName
            }
        }
    }

    // MARK: - Control bar

    private var controlBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Text("Monitoring")
                    .font(.title3.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)

                if monitoringService.isMonitoring {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(DashboardTheme.success)
                            .frame(width: 6, height: 6)
                            .modifier(PulseModifier())
                        Text(MonitoringSample.formatDuration(monitoringService.uptime))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(DashboardTheme.textSecondary)
                    }
                }

                Spacer()

                Picker("Interface", selection: $selectedInterfaceName) {
                    Text("Sélectionner…").tag(nil as String?)
                    ForEach(activeInterfaces) { iface in
                        Label(iface.displayName, systemImage: iface.type.icon)
                            .tag(iface.bsdName as String?)
                    }
                }
                .frame(width: 200)

                TimeWindowPicker(selection: $timeWindow)
                    .help("Fenêtre temporelle affichée sur les graphiques")

                if monitoringService.isMonitoring {
                    Button("Arrêter") { monitoringService.stop() }
                        .buttonStyle(DashboardDestructiveButtonStyle())
                        .help("Arrêter la collecte de métriques")
                } else {
                    Button {
                        startMonitoring()
                    } label: {
                        Label("Démarrer", systemImage: "play.fill")
                    }
                    .buttonStyle(DashboardPrimaryButtonStyle())
                    .disabled(selectedInterface == nil)
                    .help(selectedInterface == nil ? "Sélectionnez d'abord une interface" : "Démarrer le monitoring en temps réel")
                }
            }

            if !monitoringService.isMonitoring {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.accentText)
                    Text("Mesure le débit, la latence, le jitter, la résolution DNS et les pertes de paquets en temps réel.")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textSecondary)
                    Spacer()
                }
            }
        }
        .padding(.horizontal, DashboardTheme.contentPadding)
        .padding(.vertical, 12)
    }

    // MARK: - Live stats row

    private var liveStatsRow: some View {
        HStack(spacing: DashboardTheme.componentSpacing) {
            liveStatCard(
                "Débit entrant",
                value: MonitoringSample.formatThroughput(monitoringService.currentThroughputIn),
                icon: "arrow.down",
                color: DashboardTheme.accent,
                help: "Débit de réception actuel sur l'interface sélectionnée (bytes/s)"
            )
            liveStatCard(
                "Débit sortant",
                value: MonitoringSample.formatThroughput(monitoringService.currentThroughputOut),
                icon: "arrow.up",
                color: DashboardTheme.brandPeach,
                help: "Débit d'émission actuel sur l'interface sélectionnée (bytes/s)"
            )
            liveStatCard(
                "Latence",
                value: MonitoringSample.formatLatency(monitoringService.currentLatency),
                icon: "clock",
                color: latencyColor,
                help: "Aller-retour ping vers \(monitoringService.pingTargetLabel) · vert < 20 ms · orange < 100 ms · rouge ≥ 100 ms"
            )
            liveStatCard(
                "Jitter",
                value: MonitoringSample.formatLatency(monitoringService.currentJitter),
                icon: "waveform.path",
                color: jitterColor,
                help: "Variation de latence entre deux pings consécutifs · vert < 5 ms · orange < 20 ms · rouge ≥ 20 ms"
            )
            liveStatCard(
                "DNS",
                value: MonitoringSample.formatLatency(displayedSamples.last?.dnsResolutionTime),
                icon: "globe",
                color: DashboardTheme.chartBlue,
                help: "Temps de résolution DNS pour apple.com (mesure la réactivité du résolveur DNS)"
            )
            liveStatCard(
                "Perte",
                value: String(format: "%.1f%%", monitoringService.currentPacketLoss * 100),
                icon: "exclamationmark.triangle",
                color: lossColor,
                help: "Pourcentage de pings sans réponse sur les 30 derniers échantillons · vert < 1% · orange < 5% · rouge ≥ 5%"
            )
        }
    }

    private func liveStatCard(_ title: String, value: String, icon: String, color: Color, help: String = "") -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textSecondary)
            }
            Text(value)
                .font(.system(.title3, design: .rounded).bold())
                .foregroundStyle(DashboardTheme.textPrimary)
                .contentTransition(.numericText())
                .animation(DashboardTheme.prefersReducedMotion ? nil : .easeInOut(duration: 0.3), value: value)
        }
        .frame(maxWidth: .infinity)
        .glassCard(padding: 12)
        .help(help)
    }

    // MARK: - Throughput legend

    private var throughputLegend: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Circle().fill(DashboardTheme.accent).frame(width: 6, height: 6)
                    Text("IN")
                        .font(.caption2.bold())
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
                MonoText(text: MonitoringSample.formatThroughput(displayedStats.peakThroughputIn), color: DashboardTheme.textSecondary, size: 10)
                Text("pic")
                    .font(.system(size: 9))
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Circle().fill(DashboardTheme.brandPeach).frame(width: 6, height: 6)
                    Text("OUT")
                        .font(.caption2.bold())
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
                MonoText(text: MonitoringSample.formatThroughput(displayedStats.peakThroughputOut), color: DashboardTheme.textSecondary, size: 10)
                Text("pic")
                    .font(.system(size: 9))
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
            Spacer()
            HStack(spacing: 4) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 9))
                    .foregroundStyle(DashboardTheme.accentText)
                MonoText(text: MonitoringSample.formatDataVolume(displayedStats.totalBytesIn), color: DashboardTheme.textSecondary, size: 10)
            }
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.circle")
                    .font(.system(size: 9))
                    .foregroundStyle(DashboardTheme.brandPeach)
                MonoText(text: MonitoringSample.formatDataVolume(displayedStats.totalBytesOut), color: DashboardTheme.textSecondary, size: 10)
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Detailed stats

    private var detailedStatsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Statistiques détaillées", icon: "tablecells")

            HStack(spacing: DashboardTheme.componentSpacing) {
                // Latence détaillée
                statsCard("Latence") {
                    statsRow("Moyenne", MonitoringSample.formatLatency(displayedStats.avgLatency))
                    statsRow("Minimum", MonitoringSample.formatLatency(displayedStats.minLatency))
                    statsRow("Maximum", MonitoringSample.formatLatency(displayedStats.maxLatency))
                    statsRow("Jitter moyen", MonitoringSample.formatLatency(displayedStats.avgJitter))
                }

                // Débit détaillé
                statsCard("Débit") {
                    statsRow("Moy. entrant", MonitoringSample.formatThroughput(displayedStats.avgThroughputIn))
                    statsRow("Moy. sortant", MonitoringSample.formatThroughput(displayedStats.avgThroughputOut))
                    statsRow("Pic entrant", MonitoringSample.formatThroughput(displayedStats.peakThroughputIn))
                    statsRow("Pic sortant", MonitoringSample.formatThroughput(displayedStats.peakThroughputOut))
                }

                // Session
                statsCard("Session") {
                    statsRow("Durée", MonitoringSample.formatDuration(displayedStats.duration))
                    statsRow("Échantillons", "\(displayedStats.sampleCount)")
                    statsRow("Total reçu", MonitoringSample.formatDataVolume(displayedStats.totalBytesIn))
                    statsRow("Total envoyé", MonitoringSample.formatDataVolume(displayedStats.totalBytesOut))
                }

                // Fiabilité
                statsCard("Fiabilité") {
                    statsRow("Perte paquets", String(format: "%.1f%%", displayedStats.packetLoss * 100))
                    statsRow("Qualité", "\(displayedStats.qualityScore)/100")
                    statsRow("Verdict", displayedStats.qualityLabel)
                    statsRow("Cible ping", monitoringService.pingTargetLabel)
                }
            }
        }
    }

    // MARK: - Helper views

    private func chartSection<Content: View>(_ title: String, icon: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                sectionHeader(title, icon: icon)
                if let subtitle {
                    Text("— \(subtitle)")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
            }
            content()
                .glassCard(padding: 16)
        }
    }

    /// Légende de couleur compacte sous un graphique.
    private func chartColorLegend(items: [(String, Color)]) -> some View {
        HStack(spacing: 12) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 4) {
                    Circle()
                        .fill(items[i].1)
                        .frame(width: 5, height: 5)
                    Text(items[i].0)
                        .font(.system(size: 9))
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
            }
            Spacer()
        }
        .padding(.top, 4)
    }

    private func sectionHeader(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(DashboardTheme.accentText)
            Text(title.uppercased())
                .font(.caption.bold())
                .tracking(1)
                .foregroundStyle(DashboardTheme.textTertiary)
        }
    }

    private func statsCard(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(DashboardTheme.textSecondary)
            VStack(alignment: .leading, spacing: 6) {
                rows()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 14)
    }

    private func statsRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(DashboardTheme.textTertiary)
            Spacer()
            MonoText(text: value, color: DashboardTheme.textPrimary, size: 11)
        }
    }

    // MARK: - Actions

    private func startMonitoring() {
        guard let iface = selectedInterface else { return }
        monitoringService.start(interface: iface.bsdName, gateway: iface.gateway)
    }

    // MARK: - Colors

    private var latencyColor: Color {
        guard let ms = monitoringService.currentLatency else { return DashboardTheme.textTertiary }
        if ms < 20 { return DashboardTheme.success }
        if ms < 100 { return DashboardTheme.warning }
        return DashboardTheme.destructive
    }

    private var jitterColor: Color {
        guard let ms = monitoringService.currentJitter else { return DashboardTheme.textTertiary }
        if ms < 5 { return DashboardTheme.success }
        if ms < 20 { return DashboardTheme.warning }
        return DashboardTheme.destructive
    }

    private var lossColor: Color {
        let loss = monitoringService.currentPacketLoss
        if loss < 0.01 { return DashboardTheme.success }
        if loss < 0.05 { return DashboardTheme.warning }
        return DashboardTheme.destructive
    }
}

// MARK: - Pulse animation modifier

private struct PulseModifier: ViewModifier {
    @State private var isPulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isPulsing && !reduceMotion ? 0.4 : 1.0)
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 1.5).repeatForever(autoreverses: true),
                value: isPulsing
            )
            .onAppear { isPulsing = true }
    }
}
