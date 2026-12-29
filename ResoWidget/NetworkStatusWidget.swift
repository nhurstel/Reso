import WidgetKit
import SwiftUI

// MARK: - Timeline Provider

struct NetworkStatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> NetworkStatusEntry {
        NetworkStatusEntry(date: Date(), data: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (NetworkStatusEntry) -> Void) {
        // La galerie de widgets montre un exemple, pas un état vide.
        completion(NetworkStatusEntry(date: Date(), data: context.isPreview ? .placeholder : WidgetDataProvider.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NetworkStatusEntry>) -> Void) {
        let now = Date()
        let entries = NetworkStatusEntry.timeline(for: WidgetDataProvider.load(), at: now)
        // L'app demande un rechargement à chaque changement. À défaut, relecture toutes les 15 minutes.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(WidgetData.refreshInterval))))
    }
}

// MARK: - Entry

struct NetworkStatusEntry: TimelineEntry {
    let date: Date
    /// Nil : l'app n'a encore rien publié.
    let data: WidgetData?

    var isStale: Bool { data.map { date >= $0.staleDate } ?? false }

    /// La seconde entrée signale la péremption à l'heure exacte, même sans relecture.
    static func timeline(for data: WidgetData?, at date: Date) -> [NetworkStatusEntry] {
        let entry = NetworkStatusEntry(date: date, data: data)
        guard let data, data.staleDate > date else { return [entry] }
        return [entry, NetworkStatusEntry(date: data.staleDate, data: data)]
    }
}

// MARK: - Exemple

extension WidgetData {
    static let placeholder = WidgetData(
        activeInterfaceName: "Wi-Fi",
        activeIP: "192.168.1.42",
        ssid: "Bureau",
        isConnected: true,
        lastUpdated: Date(),
        throughputSamples: [12, 40, 32, 88, 64, 120, 96, 140].enumerated().map { index, value in
            ThroughputSample(
                timestamp: Date().addingTimeInterval(Double(index - 8)),
                bytesIn: value * 10_000, bytesOut: value * 2_000)
        },
        favoriteProfiles: [
            .init(id: UUID(), name: "Bureau", interfaceName: "Wi-Fi", summary: "DHCP"),
            .init(id: UUID(), name: "Laboratoire", interfaceName: "Ethernet", summary: "192.168.1.10")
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
        .description("Interface active, adresse IP, débit et profils favoris")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Vue selon la taille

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
        // Des valeurs périmées passent en texte secondaire.
        .foregroundStyle(entry.isStale ? DashboardTheme.secondary : DashboardTheme.ink)
        .containerBackground(DashboardTheme.background, for: .widget)
    }
}
