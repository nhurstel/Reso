import Charts
import SwiftUI

// MARK: - Thresholds

/// State of a measurement. The table and the charts share the thresholds.
enum MeasureLevel {
    static let latencyAlert = 20.0
    static let latencyCritical = 100.0

    static func latency(_ ms: Double?) -> StatusLevel { level(ms, alert: latencyAlert, critical: latencyCritical) }
    static func jitter(_ ms: Double?) -> StatusLevel { level(ms, alert: 5, critical: 20) }
    /// Share of lost packets, from 0 to 1.
    static func packetLoss(_ loss: Double) -> StatusLevel { level(loss, alert: 0.01, critical: 0.05) }

    static func name(_ level: StatusLevel) -> String {
        switch level {
        case .critical: return String(localized: "Critical")
        case .lost:     return String(localized: "Connection lost")
        case .alert:    return String(localized: "Warning")
        case .stale:    return String(localized: "Outdated")
        case .unknown:  return String(localized: "Unknown")
        case .empty:    return String(localized: "No data")
        case .normal:   return "OK"
        }
    }

    private static func level(_ value: Double?, alert: Double, critical: Double) -> StatusLevel {
        guard let value else { return .empty }
        if value >= critical { return .critical }
        return value >= alert ? .alert : .normal
    }
}

// MARK: - Scale

enum ChartScale {
    /// Smallest round value (1, 2 or 5 times a power of 10) at least equal to `value`.
    static func ceiling(_ value: Double) -> Double {
        guard value > 1 else { return 1 }
        let unit = pow(10, floor(log10(value)))
        return ([1, 2, 5].first { $0 * unit >= value } ?? 10) * unit
    }

    /// Spreads increasing positions by at least `gap`, without going past `limit`.
    static func spread(_ positions: [CGFloat], gap: CGFloat, limit: CGFloat) -> [CGFloat] {
        var result = positions
        for index in result.indices.dropFirst() {
            result[index] = max(result[index], result[index - 1] + gap)
        }
        var ceiling = limit
        for index in result.indices.reversed() {
            result[index] = min(result[index], ceiling)
            ceiling = result[index] - gap
        }
        return result
    }
}

// MARK: - TimeChart

/// Curves over a period: main series in 3 px, secondary in 1 px, dotted thresholds.
/// A missing measurement interrupts the curve.
struct TimeChart: View {
    struct Series: Identifiable {
        let name: String
        var isMain = false
        let value: (MonitoringSample) -> Double?
        var id: String { name }
    }

    struct Threshold: Identifiable {
        let name: String
        let value: Double
        var id: String { name }
    }

    let title: String
    let samples: [MonitoringSample]
    let window: TimeInterval
    let series: [Series]
    var thresholds: [Threshold] = []
    var height: CGFloat = 140
    let format: (Double) -> String

    private struct Point: Identifiable {
        let id: UUID
        let date: Date
        let value: Double
        let segment: String
    }

    /// Space reserved on the right of the plot to name each curve at its end.
    private static let labelWidth: CGFloat = 150
    private static let labelHeight: CGFloat = 16
    private static let tickLength: CGFloat = 4

    private var end: Date { samples.last?.timestamp ?? Date() }
    private var start: Date { end.addingTimeInterval(-window) }

    private var top: Double {
        let values = series.flatMap { series in samples.compactMap(series.value) }
        // The first threshold stays visible: the margin before the warning can be read directly.
        return ChartScale.ceiling(max(values.max() ?? 0, (thresholds.first?.value ?? 0) * 1.1))
    }

    private func points(_ series: Series) -> [Point] {
        var segment = 0
        var points: [Point] = []
        for sample in samples {
            guard let value = series.value(sample) else {
                segment += 1
                continue
            }
            points.append(Point(
                id: sample.id, date: sample.timestamp, value: value, segment: "\(series.name) \(segment)"))
        }
        return points
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title)
            chart
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(
            series.map { String(localized: "\($0.name): \(lastValue($0).map(format) ?? String(localized: "no data"))") }.joined(separator: ", "))
    }

    private var chart: some View {
        let top = top
        return Chart {
            ForEach(thresholds.filter { $0.value <= top }) { threshold in
                RuleMark(y: .value(threshold.name, threshold.value))
                    .lineStyle(StrokeStyle(lineWidth: DashboardTheme.Stroke.normal, dash: [2, 4]))
            }
            ForEach(series) { series in
                ForEach(points(series)) { point in
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value(series.name, point.value),
                        series: .value("Series", point.segment))
                    .lineStyle(StrokeStyle(
                        lineWidth: series.isMain ? DashboardTheme.Stroke.strong : DashboardTheme.Stroke.normal))
                }
            }
        }
        .foregroundStyle(DashboardTheme.ink)
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...top)
        .chartXAxis {
            AxisMarks(values: ages.map { end.addingTimeInterval(-$0) }) { mark in
                AxisTick(length: Self.tickLength, stroke: StrokeStyle(lineWidth: DashboardTheme.Stroke.normal))
                    .foregroundStyle(DashboardTheme.ink)
                // Charts only adds the tick length for a centered label.
                let anchor = anchor(mark.index)
                AxisValueLabel(
                    anchor: anchor, horizontalSpacing: 0, verticalSpacing: anchor == .top ? 3 : Self.tickLength + 3
                ) {
                    Text(ageTitle(mark.index))
                        .font(DashboardTheme.captionFont)
                        .foregroundStyle(DashboardTheme.ink)
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, top / 2, top]) { mark in
                AxisTick(length: Self.tickLength, stroke: StrokeStyle(lineWidth: DashboardTheme.Stroke.normal))
                    .foregroundStyle(DashboardTheme.ink)
                AxisValueLabel(horizontalSpacing: Self.tickLength + 4) {
                    if let value = mark.as(Double.self) {
                        Text(tickTitle(value))
                            .font(DashboardTheme.captionFont)
                            .foregroundStyle(DashboardTheme.ink)
                            .monospacedDigit()
                            .frame(width: 66, alignment: .trailing)
                    }
                }
            }
        }
        .chartPlotStyle { plot in
            plot.overlay(alignment: .bottom) { Rule() }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                let frame = geometry[proxy.plotAreaFrame]
                ForEach(labels(proxy, top: top), id: \.text) { label in
                    Text(label.text)
                        .font(DashboardTheme.captionFont.weight(label.isMain ? .bold : .regular))
                        .monospacedDigit()
                        .frame(width: Self.labelWidth - 10, height: Self.labelHeight, alignment: .leading)
                        .position(x: frame.maxX + 10 + (Self.labelWidth - 10) / 2, y: frame.minY + label.y)
                }
            }
        }
        .padding(.trailing, Self.labelWidth)
        .frame(height: height)
    }

    /// Tick label without a useless decimal: "20 ms", not "20.0 ms".
    private func tickTitle(_ value: Double) -> String {
        value == 0 ? "0" : format(value).replacingOccurrences(of: #"[.,]0+(?=\D)"#, with: "", options: .regularExpression)
    }

    // MARK: - Time axis

    private var step: TimeInterval { window > 60 ? 60 : 15 }

    /// Ages of the tick marks, oldest first: 60, 45, 30, 15, 0.
    private var ages: [TimeInterval] { Array(stride(from: window, through: 0, by: -step)) }

    private func ageTitle(_ index: Int) -> String {
        guard ages.indices.contains(index), ages[index] > 0 else { return String(localized: "Now") }
        return step < 60 ? String(localized: "−\(Int(ages[index])) s") : String(localized: "−\(Int(ages[index] / 60)) min")
    }

    private func anchor(_ index: Int) -> UnitPoint {
        if index == 0 { return .topLeading }
        return index == ages.count - 1 ? .topTrailing : .top
    }

    // MARK: - Labels at the end of the curves

    private struct EndLabel {
        let text: String
        let isMain: Bool
        var y: CGFloat
    }

    private func lastValue(_ series: Series) -> Double? {
        samples.last { series.value($0) != nil }.flatMap(series.value)
    }

    /// Name of the curves, at the height of their last value, and of the visible thresholds.
    private func labels(_ proxy: ChartProxy, top: Double) -> [EndLabel] {
        let curves = series.compactMap { series -> EndLabel? in
            guard let value = lastValue(series), let y = proxy.position(forY: value) else { return nil }
            return EndLabel(text: String(localized: "\(series.name): \(format(value))"), isMain: series.isMain, y: y)
        }
        let limits = thresholds.filter { $0.value <= top }.compactMap { threshold in
            proxy.position(forY: threshold.value).map {
                EndLabel(text: String(localized: "\(threshold.name): \(tickTitle(threshold.value))"), isMain: false, y: $0)
            }
        }
        var labels = (curves + limits).sorted { $0.y < $1.y }
        let positions = ChartScale.spread(
            labels.map(\.y), gap: Self.labelHeight, limit: proxy.plotAreaSize.height)
        for (index, y) in positions.enumerated() { labels[index].y = y }
        return labels
    }
}
