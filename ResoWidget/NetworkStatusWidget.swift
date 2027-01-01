import WidgetKit
import SwiftUI

// MARK: - Timeline Provider

struct NetworkStatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> NetworkStatusEntry {
        NetworkStatusEntry(date: Date(), data: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (NetworkStatusEntry) -> Void) {
        // The widget gallery shows an example, not an empty state.
        completion(NetworkStatusEntry(date: Date(), data: context.isPreview ? .placeholder : WidgetDataProvider.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NetworkStatusEntry>) -> Void) {
        let now = Date()
        let entries = NetworkStatusEntry.timeline(for: WidgetDataProvider.load(), at: now)
        // The app requests a reload at each change. Otherwise, read again every 15 minutes.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(WidgetData.refreshInterval))))
    }
}

// MARK: - Entry

struct NetworkStatusEntry: TimelineEntry {
    let date: Date
    /// Nil: the app has not published anything yet.
    let data: WidgetData?

    var isStale: Bool { data.map { date >= $0.staleDate } ?? false }

    /// The second entry reports outdated data at the exact time, even without a new read.
    static func timeline(for data: WidgetData?, at date: Date) -> [NetworkStatusEntry] {
        let entry = NetworkStatusEntry(date: date, data: data)
        guard let data, data.staleDate > date else { return [entry] }
        return [entry, NetworkStatusEntry(date: data.staleDate, data: data)]
    }
}

// MARK: - Example

extension WidgetData {
    static let placeholder = WidgetData(
        activeInterfaceName: "Wi-Fi",
        activeIP: "192.168.1.42",
        ssid: "Office",
        isConnected: true,
        lastUpdated: Date(),
        throughputSamples: [12, 40, 32, 88, 64, 120, 96, 140].enumerated().map { index, value in
            ThroughputSample(
                timestamp: Date().addingTimeInterval(Double(index - 8)),
                bytesIn: value * 10_000, bytesOut: value * 2_000)
        },
        favoriteProfiles: [
            .init(id: UUID(), name: "Office", interfaceName: "Wi-Fi", summary: "DHCP"),
            .init(id: UUID(), name: "Workshop", interfaceName: "Ethernet", summary: "192.168.1.10")
        ]
    )
}

// MARK: - Widget

struct NetworkStatusWidget: Widget {
    let kind: String = "NetworkStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NetworkStatusProvider()) { entry in
            NetworkStatusWidgetView(entry: entry)
        }
        .configurationDisplayName("Reso")
        .description("Active interface, IP address, throughput and favorite profiles")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - View for each size

struct NetworkStatusWidgetView: View {
    let entry: NetworkStatusEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            switch family {
            case .systemMedium: MediumWidgetView(entry: entry)
            case .systemLarge:  LargeWidgetView(entry: entry)
            default:            SmallWidgetView(entry: entry)
            }
        }
        .font(DashboardTheme.bodyFont)
        // Outdated values switch to secondary text.
        .foregroundStyle(entry.isStale ? DashboardTheme.secondary : DashboardTheme.ink)
        .containerBackground(DashboardTheme.background, for: .widget)
    }
}
