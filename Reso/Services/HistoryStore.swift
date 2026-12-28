import Foundation

// MARK: - HistoryStore
// Dernières configurations appliquées, de la plus récente à la plus ancienne.

@MainActor
final class HistoryStore: EncryptedStore<NetworkConfigSnapshot> {

    var snapshots: [NetworkConfigSnapshot] { items }

    private let defaults: UserDefaults

    init(storage: StorageLocation, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init(name: "history", storage: storage)
    }

    /// Nombre max d'entrées, configurable dans les Préférences.
    private var maxEntries: Int {
        let value = defaults.integer(forKey: AppSettings.historyMaxEntriesKey)
        return value > 0 ? value : AppSettings.defaultMaxEntries
    }

    /// Enregistre l'application d'un profil (succès ou échec).
    func record(profile: NetworkProfile, success: Bool, errorMessage: String? = nil) {
        let snapshot = NetworkConfigSnapshot(profile: profile, success: success, errorMessage: errorMessage)
        let limit = maxEntries
        mutate { $0 = Array(([snapshot] + $0).prefix(limit)) }
        ResoLogger.profiles.info("Historique : \(profile.name) — \(success ? "succès" : "échec")")
    }

    func clearHistory() {
        mutate { $0 = [] }
        ResoLogger.profiles.info("Historique effacé")
    }
}
