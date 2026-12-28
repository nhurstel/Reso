import SwiftUI
import Charts

// MARK: - ThroughputChart
// Graphe temps réel du débit entrant/sortant avec animation fluide.

struct ThroughputChart: View {
    let samples: [MonitoringSample]
    let timeWindow: TimeInterval
    var compact: Bool = false

    private var xDomain: ClosedRange<Date> {
        let now = Date()
        return now.addingTimeInterval(-timeWindow)...now
    }

    var body: some View {
        Chart {
            ForEach(samples) { sample in
                LineMark(
                    x: .value("Temps", sample.timestamp),
                    y: .value("Entrant", sample.throughputIn),
                    series: .value("Direction", "IN")
                )
                .foregroundStyle(DashboardTheme.accentText)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2))

                AreaMark(
                    x: .value("Temps", sample.timestamp),
                    y: .value("Entrant", sample.throughputIn),
                    series: .value("Direction", "IN")
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [DashboardTheme.accent.opacity(0.25), DashboardTheme.accent.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Temps", sample.timestamp),
                    y: .value("Sortant", sample.throughputOut),
                    series: .value("Direction", "OUT")
                )
                .foregroundStyle(DashboardTheme.brandPeach)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 1.5))

                AreaMark(
                    x: .value("Temps", sample.timestamp),
                    y: .value("Sortant", sample.throughputOut),
                    series: .value("Direction", "OUT")
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [DashboardTheme.brandPeach.opacity(0.15), DashboardTheme.brandPeach.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .chartXScale(domain: xDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: compact ? 3 : 6)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.3))
                    .foregroundStyle(DashboardTheme.subtleBorder)
                AxisValueLabel(format: .dateTime.hour().minute())
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.3))
                    .foregroundStyle(DashboardTheme.subtleBorder)
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(MonitoringSample.formatThroughput(v))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }
            }
        }
        .chartLegend(compact ? .hidden : .visible)
        .frame(height: compact ? 120 : 200)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .interactiveSpring(duration: 0.3), value: samples.count)
    }
}

// MARK: - LatencyChart

struct LatencyChart: View {
    let samples: [MonitoringSample]
    let timeWindow: TimeInterval
    var compact: Bool = false

    private var xDomain: ClosedRange<Date> {
        let now = Date()
        return now.addingTimeInterval(-timeWindow)...now
    }

    private var validSamples: [MonitoringSample] {
        samples.filter { $0.latency != nil }
    }

    var body: some View {
        Chart {
            ForEach(validSamples) { sample in
                LineMark(
                    x: .value("Temps", sample.timestamp),
                    y: .value("Latence", sample.latency ?? 0)
                )
                .foregroundStyle(latencyGradient)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 1.5))

                if !compact {
                    PointMark(
                        x: .value("Temps", sample.timestamp),
                        y: .value("Latence", sample.latency ?? 0)
                    )
                    .foregroundStyle(latencyColor(sample.latency ?? 0))
                    .symbolSize(12)
                }
            }
        }
        .chartXScale(domain: xDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: compact ? 3 : 6)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.3))
                    .foregroundStyle(DashboardTheme.subtleBorder)
                AxisValueLabel(format: .dateTime.hour().minute())
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.3))
                    .foregroundStyle(DashboardTheme.subtleBorder)
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(String(format: "%.0f ms", v))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }
            }
        }
        .frame(height: compact ? 80 : 160)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .interactiveSpring(duration: 0.3), value: samples.count)
    }

    private var latencyGradient: LinearGradient {
        LinearGradient(
            colors: [DashboardTheme.success, DashboardTheme.warning, DashboardTheme.destructive],
            startPoint: .bottom,
            endPoint: .top
        )
    }

    private func latencyColor(_ ms: Double) -> Color {
        if ms < 20 { return DashboardTheme.success }
        if ms < 100 { return DashboardTheme.warning }
        return DashboardTheme.destructive
    }
}

// MARK: - JitterChart

struct JitterChart: View {
    let samples: [MonitoringSample]
    let timeWindow: TimeInterval

    private var xDomain: ClosedRange<Date> {
        let now = Date()
        return now.addingTimeInterval(-timeWindow)...now
    }

    private var validSamples: [MonitoringSample] {
        samples.filter { $0.jitter != nil }
    }

    var body: some View {
        Chart {
            ForEach(validSamples) { sample in
                BarMark(
                    x: .value("Temps", sample.timestamp),
                    y: .value("Gigue", sample.jitter ?? 0)
                )
                .foregroundStyle(jitterColor(sample.jitter ?? 0).opacity(0.7))
            }
        }
        .chartXScale(domain: xDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.3))
                    .foregroundStyle(DashboardTheme.subtleBorder)
                AxisValueLabel(format: .dateTime.hour().minute())
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.3))
                    .foregroundStyle(DashboardTheme.subtleBorder)
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(String(format: "%.0f ms", v))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }
            }
        }
        .frame(height: 160)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .interactiveSpring(duration: 0.3), value: samples.count)
    }

    private func jitterColor(_ ms: Double) -> Color {
        if ms < 5 { return DashboardTheme.success }
        if ms < 20 { return DashboardTheme.warning }
        return DashboardTheme.destructive
    }
}

// MARK: - DNSChart

struct DNSChart: View {
    let samples: [MonitoringSample]
    let timeWindow: TimeInterval

    private var xDomain: ClosedRange<Date> {
        let now = Date()
        return now.addingTimeInterval(-timeWindow)...now
    }

    private var validSamples: [MonitoringSample] {
        samples.filter { $0.dnsResolutionTime != nil }
    }

    var body: some View {
        Chart {
            ForEach(validSamples) { sample in
                LineMark(
                    x: .value("Temps", sample.timestamp),
                    y: .value("DNS", sample.dnsResolutionTime ?? 0)
                )
                .foregroundStyle(DashboardTheme.chartBlue)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 1.5))

                AreaMark(
                    x: .value("Temps", sample.timestamp),
                    y: .value("DNS", sample.dnsResolutionTime ?? 0)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [DashboardTheme.chartBlue.opacity(0.2), DashboardTheme.chartBlue.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .chartXScale(domain: xDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.3))
                    .foregroundStyle(DashboardTheme.subtleBorder)
                AxisValueLabel(format: .dateTime.hour().minute())
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.3))
                    .foregroundStyle(DashboardTheme.subtleBorder)
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(String(format: "%.0f ms", v))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }
            }
        }
        .frame(height: 140)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .interactiveSpring(duration: 0.3), value: samples.count)
    }
}

// MARK: - PacketLossIndicator

struct PacketLossIndicator: View {
    let loss: Double // 0.0 - 1.0

    var body: some View {
        VStack(spacing: 6) {
            Text(String(format: "%.1f %%", loss * 100))
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(lossColor)
                .contentTransition(.numericText())
            Text("Perte de paquets")
                .font(.caption)
                .foregroundStyle(DashboardTheme.textSecondary)
        }
    }

    private var lossColor: Color {
        if loss < 0.01 { return DashboardTheme.success }
        if loss < 0.05 { return DashboardTheme.warning }
        return DashboardTheme.destructive
    }
}

// MARK: - QualityGauge

struct QualityGauge: View {
    let score: Int // 0-100

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                // Background arc
                Circle()
                    .trim(from: 0.0, to: 0.75)
                    .stroke(DashboardTheme.subtleBorder, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .frame(width: 80, height: 80)

                // Value arc
                Circle()
                    .trim(from: 0.0, to: CGFloat(score) / 100.0 * 0.75)
                    .stroke(scoreColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .frame(width: 80, height: 80)
                    .animation(DashboardTheme.prefersReducedMotion ? nil : .easeInOut(duration: 0.6), value: score)

                VStack(spacing: 0) {
                    Text("\(score)")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(DashboardTheme.textPrimary)
                        .contentTransition(.numericText())
                    Text(qualityLabel)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(scoreColor)
                }
            }

            Text("Qualité réseau")
                .font(.caption2)
                .foregroundStyle(DashboardTheme.textTertiary)
        }
    }

    private var scoreColor: Color {
        switch score {
        case 90...100: return DashboardTheme.success
        case 70..<90:  return DashboardTheme.success.opacity(0.75)
        case 50..<70:  return DashboardTheme.warning
        case 30..<50:  return DashboardTheme.destructive.opacity(0.65)
        default:       return DashboardTheme.destructive
        }
    }

    private var qualityLabel: String {
        NetworkQuality(score: score).rawValue
    }
}

// MARK: - TimeWindowPicker

struct TimeWindowPicker: View {
    @Binding var selection: TimeWindow

    enum TimeWindow: String, CaseIterable, Identifiable {
        case oneMinute = "60 s"
        case fiveMinutes = "5 min"

        var id: String { rawValue }

        var interval: TimeInterval {
            switch self {
            case .oneMinute:    return 60
            case .fiveMinutes:  return 300
            }
        }
    }

    var body: some View {
        Picker("Période", selection: $selection) {
            ForEach(TimeWindow.allCases) { window in
                Text(window.rawValue).tag(window)
            }
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .accessibilityLabel("Période affichée sur les graphiques")
    }
}
