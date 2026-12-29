import Foundation

// MARK: - WidgetData
// Données partagées entre l'app principale et le widget.
// Stockées via UserDefaults(suiteName:) pour fonctionner sans App Group en dev.

struct WidgetData: Codable, Equatable {
    let activeInterfaceName: String?
    let activeIP: String?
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
        let interfaceName: String
        let summary: String
    }

    /// L'app confirme les données à cet intervalle, même sans changement.
    static let refreshInterval: TimeInterval = 15 * 60
    /// Périmées après trois confirmations manquées : l'app est fermée ou le Mac en veille.
    var staleDate: Date { lastUpdated.addingTimeInterval(3 * Self.refreshInterval) }

    /// Compare ce que le widget affiche, sans tenir compte de l'heure de mise à jour.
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

    /// Nil si l'app n'a encore rien publié.
    static func load() -> WidgetData? {
        UserDefaults(suiteName: suiteName)?.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(WidgetData.self, from: $0) }
    }
}
