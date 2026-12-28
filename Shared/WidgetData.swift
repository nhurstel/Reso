import Foundation

// MARK: - WidgetData
// Données partagées entre l'app principale et le widget.
// Stockées via UserDefaults(suiteName:) pour fonctionner sans App Group en dev.

struct WidgetData: Codable, Equatable {
    let activeInterfaceName: String?
    let activeIP: String?
    let interfaceType: String?
    let ssid: String?
    let isConnected: Bool
    var lastUpdated: Date

    // Throughput (pour widget medium)
    let throughputSamples: [ThroughputSample]?

    // Profils favoris (pour widget large)
    let favoriteProfiles: [FavoriteProfileInfo]?

    struct ThroughputSample: Codable, Equatable {
        let timestamp: Date
        let bytesIn: Double
        let bytesOut: Double
    }

    struct FavoriteProfileInfo: Codable, Equatable, Identifiable {
        let id: UUID
        let name: String
        let icon: String
        let colorName: String
        let interfaceName: String
        let summary: String
    }

    /// Compare ce que le widget affiche, sans tenir compte de l'heure de mise à jour.
    func hasSameContent(as other: WidgetData) -> Bool {
        var copy = other
        copy.lastUpdated = lastUpdated
        return copy == self
    }

    static let empty = WidgetData(
        activeInterfaceName: nil,
        activeIP: nil,
        interfaceType: nil,
        ssid: nil,
        isConnected: false,
        lastUpdated: Date(),
        throughputSamples: nil,
        favoriteProfiles: nil
    )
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

    static func load() -> WidgetData {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(WidgetData.self, from: data) else {
            return .empty
        }
        return decoded
    }
}
