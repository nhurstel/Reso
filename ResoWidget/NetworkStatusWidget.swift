import WidgetKit
import SwiftUI

// MARK: - Timeline Provider

struct NetworkStatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> NetworkStatusEntry {
        NetworkStatusEntry(date: Date(), data: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (NetworkStatusEntry) -> Void) {
        let data = WidgetDataProvider.load()
        completion(NetworkStatusEntry(date: Date(), data: data))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NetworkStatusEntry>) -> Void) {
        let data = WidgetDataProvider.load()
        let entry = NetworkStatusEntry(date: Date(), data: data)
        // Refresh toutes les 15 minutes
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date())!
        let timeline = Timeline(entries: [entry], policy: .after(nextUpdate))
        completion(timeline)
    }
}

// MARK: - Entry

struct NetworkStatusEntry: TimelineEntry {
    let date: Date
    let data: WidgetData
}

// MARK: - Placeholder data

extension WidgetData {
    static let placeholder = WidgetData(
        activeInterfaceName: "Wi-Fi",
        activeIP: "192.168.1.42",
        interfaceType: "wifi",
        ssid: "MaisonWiFi",
        isConnected: true,
        lastUpdated: Date(),
        throughputSamples: [],
        favoriteProfiles: [
            .init(id: UUID(), name: "Bureau", icon: "building.2", colorName: "blue", interfaceName: "en0", summary: "DHCP"),
            .init(id: UUID(), name: "Maison", icon: "house", colorName: "green", interfaceName: "en0", summary: "192.168.1.10"),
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
        .description("État du réseau, débit et profils favoris.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Main view (dispatches by widget family)

struct NetworkStatusWidgetView: View {
    let entry: NetworkStatusEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallWidgetView(data: entry.data)
            case .systemMedium:
                MediumWidgetView(data: entry.data)
            case .systemLarge:
                LargeWidgetView(data: entry.data)
            default:
                SmallWidgetView(data: entry.data)
            }
        }
        .containerBackground(for: .widget) {
            Color(hex: "#2B2024")
        }
    }
}

// MARK: - Color(hex:) for widget

extension Color {
    init(hex str: String) {
        let cleaned = str.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255.0,
            green: Double((rgb >> 8) & 0xFF) / 255.0,
            blue: Double(rgb & 0xFF) / 255.0
        )
    }
}
