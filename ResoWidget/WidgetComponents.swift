import SwiftUI
import WidgetKit

// MARK: - Header

struct WidgetHeader: View {
    let entry: NetworkStatusEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Reso").bold()
            Spacer(minLength: 8)
            if entry.isStale {
                StatusLabel(.stale, String(localized: "Outdated"))
            } else if let date = entry.data?.lastUpdated {
                Text("Updated: \(Measure.time(date))").caption()
            }
        }
        .lineLimit(1)
    }
}

private extension View {
    func caption() -> some View {
        font(DashboardTheme.captionFont).foregroundStyle(DashboardTheme.secondary)
    }
}

// MARK: - Connection

struct WidgetConnection: View {
    let entry: NetworkStatusEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let data = entry.data {
                if let name = data.activeInterfaceName {
                    StatusLabel(entry.isStale ? .stale : .normal, name).bold()
                    if let ip = data.activeIP { Text(ip).font(DashboardTheme.dataFont) }
                    if let ssid = data.ssid { Text(ssid).caption() }
                } else {
                    StatusLabel(entry.isStale ? .stale : .alert, String(localized: "No interface"))
                }
                if entry.isStale { Text("Updated \(Measure.tableDate(data.lastUpdated))").caption().lineLimit(2) }
            } else {
                StatusLabel(.empty, String(localized: "No data"))
                Text("Open Reso.").caption()
            }
        }
        .lineLimit(1)
    }
}

// MARK: - Throughput

struct WidgetThroughput: View {
    let samples: [WidgetData.ThroughputSample]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Throughput").bold()
            if let last = samples.last {
                value(String(localized: "In"), last.bytesIn)
                value(String(localized: "Out"), last.bytesOut)
                Sparkline(samples: samples)
                    .frame(minHeight: 24, maxHeight: 48)
                    .padding(.top, 4)
            } else {
                Text("Monitoring stopped")
            }
        }
        .lineLimit(1)
    }

    private func value(_ name: String, _ bytes: Double) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            Spacer(minLength: 6)
            Text(MonitoringSample.formatThroughput(bytes)).monospacedDigit()
        }
        .font(DashboardTheme.captionFont)
    }
}

/// Incoming throughput in 3 px, outgoing in 1 px, on the same scale. A missing measurement interrupts the curve.
private struct Sparkline: View {
    let samples: [WidgetData.ThroughputSample]

    /// One measurement per second: beyond that, measurements are missing.
    private static let maximumGap: TimeInterval = 3

    var body: some View {
        GeometryReader { geometry in
            let top = max(samples.flatMap { [$0.bytesIn, $0.bytesOut] }.max() ?? 0, 1)
            line(\.bytesOut, top: top, in: geometry.size)
                .stroke(.foreground, lineWidth: DashboardTheme.Stroke.normal)
            line(\.bytesIn, top: top, in: geometry.size)
                .stroke(.foreground, lineWidth: DashboardTheme.Stroke.strong)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(DashboardTheme.separation).frame(height: DashboardTheme.Stroke.normal)
        }
        .accessibilityHidden(true)
    }

    private func line(_ value: KeyPath<WidgetData.ThroughputSample, Double>, top: Double, in size: CGSize) -> Path {
        Path { path in
            guard let first = samples.first, let last = samples.last, last.timestamp > first.timestamp else { return }
            let span = last.timestamp.timeIntervalSince(first.timestamp)
            var previous: Date?
            for sample in samples {
                let point = CGPoint(
                    x: size.width * sample.timestamp.timeIntervalSince(first.timestamp) / span,
                    y: size.height * (1 - sample[keyPath: value] / top))
                if let previous, sample.timestamp.timeIntervalSince(previous) <= Self.maximumGap {
                    path.addLine(to: point)
                } else {
                    path.move(to: point)
                }
                previous = sample.timestamp
            }
        }
    }
}
