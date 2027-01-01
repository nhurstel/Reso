import Foundation

// MARK: - WidgetData
// Data shared between the app and the widget.
// Stored through UserDefaults(suiteName:) to work without an App Group.

struct WidgetData: Codable, Equatable {
    let activeInterfaceName: String?
    let activeIP: String?
    let ssid: String?
    let isConnected: Bool
    var lastUpdated: Date

    // Throughput (medium widget)
    let throughputSamples: [ThroughputSample]?

    // Favorite profiles (large widget)
    let favoriteProfiles: [FavoriteProfileInfo]?

    struct ThroughputSample: Codable, Equatable {
        let timestamp: Date
        let bytesIn: Double
        let bytesOut: Double
    }

    struct FavoriteProfileInfo: Codable, Equatable, Identifiable {
        let id: UUID
        let name: String
        let interfaceName: String
        let summary: String
    }

    /// The app confirms the data at this interval, even without a change.
    static let refreshInterval: TimeInterval = 15 * 60
    /// Outdated after three missed confirmations: the app is closed or the Mac is asleep.
    var staleDate: Date { lastUpdated.addingTimeInterval(3 * Self.refreshInterval) }

    /// Compares what the widget shows, ignoring the update time.
    func hasSameContent(as other: WidgetData) -> Bool {
        var copy = other
        copy.lastUpdated = lastUpdated
        return copy == self
    }
}

// MARK: - WidgetDataProvider

enum WidgetDataProvider {
    static let suiteName = "com.reso.shared"
    static let key = "widgetData"

    static func save(_ data: WidgetData) {
        guard let defaults = UserDefaults(suiteName: suiteName) else { return }
        if let encoded = try? JSONEncoder().encode(data) {
            defaults.set(encoded, forKey: key)
        }
    }

    /// Nil if the app has not published anything yet.
    static func load() -> WidgetData? {
        UserDefaults(suiteName: suiteName)?.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(WidgetData.self, from: $0) }
    }
}
