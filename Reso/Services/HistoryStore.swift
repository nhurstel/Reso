import Foundation

// MARK: - HistoryStore
// Latest applied configurations, most recent first.

@MainActor
final class HistoryStore: EncryptedStore<NetworkConfigSnapshot> {

    var snapshots: [NetworkConfigSnapshot] { items }

    private let defaults: UserDefaults

    init(storage: StorageLocation, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init(name: "history", storage: storage)
    }

    /// Maximum number of entries, set in Settings.
    private var maxEntries: Int {
        let value = defaults.integer(forKey: AppSettings.historyMaxEntriesKey)
        return value > 0 ? value : AppSettings.defaultMaxEntries
    }

    /// Records the application of a profile (success or failure).
    func record(profile: NetworkProfile, success: Bool, errorMessage: String? = nil) {
        let snapshot = NetworkConfigSnapshot(profile: profile, success: success, errorMessage: errorMessage)
        let limit = maxEntries
        mutate { $0 = Array(([snapshot] + $0).prefix(limit)) }
        ResoLogger.profiles.info("History: \(profile.name), \(success ? "success" : "failure")")
    }

    func clearHistory() {
        mutate { $0 = [] }
        ResoLogger.profiles.info("History cleared")
    }
}
