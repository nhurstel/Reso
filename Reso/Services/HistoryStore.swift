import Foundation

// MARK: - HistoryStore
// Persiste les N dernières configurations réseau appliquées (FIFO).
// Chiffrement AES-256-GCM via EncryptionService (même clé que ProfileStore).
// Migration automatique : les fichiers JSON non chiffrés sont chiffrés au premier load.

@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var snapshots: [NetworkConfigSnapshot] = []

    private let storageURL: URL
    private var encryptionKey: Data?

    /// Nombre max d'entrées, configurable via Préférences.
    /// Mis en cache pour éviter un accès UserDefaults à chaque appel de `record()`.
    private var maxEntries: Int = {
        let val = UserDefaults.standard.integer(forKey: AppSettings.historyMaxEntriesKey)
        return val > 0 ? val : AppSettings.defaultMaxEntries
    }()

    private var defaultsObserver: Any?

    private static var defaultStorageURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Reso", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }

    /// Init de production.
    convenience init() {
        self.init(storageURL: nil)
    }

    /// Init avec injection d'URL (pour les tests).
    init(storageURL: URL? = nil) {
        self.storageURL = storageURL ?? Self.defaultStorageURL

        do {
            encryptionKey = try KeychainService.getOrCreateKey()
        } catch {
            ResoLogger.profiles.error("Clé de chiffrement indisponible pour l'historique : \(error.localizedDescription)")
        }

        // Synchroniser le cache maxEntries à chaque modification de UserDefaults
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let val = UserDefaults.standard.integer(forKey: AppSettings.historyMaxEntriesKey)
                self.maxEntries = val > 0 ? val : AppSettings.defaultMaxEntries
            }
        }

        // Différer le load pour ne pas publier pendant la construction des vues
        Task { @MainActor [weak self] in
            self?.load()
        }
    }

    deinit {
        if let observer = defaultsObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Public

    /// Enregistre l'application d'un profil (succès ou échec).
    func record(profile: NetworkProfile, success: Bool, errorMessage: String? = nil) {
        let snapshot = NetworkConfigSnapshot(
            profile: profile,
            success: success,
            errorMessage: errorMessage
        )
        snapshots.insert(snapshot, at: 0)

        // Conserver uniquement les N derniers
        if snapshots.count > maxEntries {
            snapshots = Array(snapshots.prefix(maxEntries))
        }

        save()
        ResoLogger.log(ResoLogger.profiles, category: "history", level: .info, "Historique : \(profile.name) — \(success ? "succès" : "échec")")
    }

    /// Efface tout l'historique.
    func clearHistory() {
        snapshots.removeAll()
        save()
        ResoLogger.log(ResoLogger.profiles, category: "history", level: .info, "Historique effacé")
    }

    // MARK: - Persistence (chiffrée)

    private func save() {
        // Capturer les valeurs sur MainActor avant de basculer en background.
        let snapshot = snapshots
        let key = encryptionKey
        let url = storageURL

        Task.detached(priority: .utility) {
            do {
                guard let key else {
                    throw AppError.encryptionError("Clé de chiffrement absente — sauvegarde historique annulée")
                }
                let encoder = JSONEncoder()
                encoder.outputFormatting = .prettyPrinted
                encoder.dateEncodingStrategy = .iso8601
                let jsonData = try encoder.encode(snapshot)
                let dataToWrite = try EncryptionService.encrypt(jsonData, key: key, aad: url.path.data(using: .utf8))
                try dataToWrite.write(to: url, options: .atomic)
            } catch {
                ResoLogger.profiles.error("Sauvegarde historique échouée : \(error.localizedDescription)")
            }
        }
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else { return }
        do {
            let rawData = try Data(contentsOf: storageURL)

            let jsonData: Data
            if EncryptionService.isEncrypted(rawData) {
                guard let key = encryptionKey else {
                    throw AppError.encryptionError("Clé de chiffrement non disponible pour déchiffrer l'historique")
                }
                jsonData = try EncryptionService.decrypt(rawData, key: key, aad: storageURL.path.data(using: .utf8))
            } else {
                jsonData = rawData
            }

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            snapshots = try decoder.decode([NetworkConfigSnapshot].self, from: jsonData)
            ResoLogger.profiles.info("\(self.snapshots.count) entrée(s) d'historique chargée(s)")

            // Migration automatique : re-sauvegarder chiffré si chargé en clair
            if !EncryptionService.isEncrypted(rawData), encryptionKey != nil {
                save()
                ResoLogger.profiles.info("Migration chiffrement historique effectuée")
            }
        } catch {
            ResoLogger.profiles.error("Chargement historique échoué : \(error.localizedDescription)")
        }
    }
}
