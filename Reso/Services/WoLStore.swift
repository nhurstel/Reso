import Foundation

// MARK: - WoLStore
// Persistance chiffrée des appareils WoL sauvegardés.

@MainActor
final class WoLStore: ObservableObject {
    @Published private(set) var devices: [WoLDevice] = []

    private let storageURL: URL
    private var encryptionKey: Data?

    private static var defaultStorageURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Reso", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("wol_devices.json")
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
            ResoLogger.scanner.error("WoL — clé de chiffrement indisponible : \(error.localizedDescription)")
        }

        Task { @MainActor [weak self] in
            self?.load()
        }
    }

    // MARK: - CRUD

    func add(_ device: WoLDevice) {
        // Éviter les doublons par MAC
        if devices.contains(where: { $0.macAddress.lowercased() == device.macAddress.lowercased() }) {
            return
        }
        devices.append(device)
        save()
        ResoLogger.scanner.info("WoL — appareil sauvegardé : \(device.name) (\(device.macAddress))")
    }

    func delete(_ device: WoLDevice) {
        devices.removeAll { $0.id == device.id }
        save()
    }

    func recordWake(_ device: WoLDevice) {
        guard let idx = devices.firstIndex(where: { $0.id == device.id }) else { return }
        devices[idx].lastWakeAt = Date()
        save()
    }

    func updateName(_ device: WoLDevice, name: String) {
        guard let idx = devices.firstIndex(where: { $0.id == device.id }) else { return }
        devices[idx].name = name
        save()
    }

    // MARK: - Persistence

    private func save() {
        // Capturer les valeurs sur MainActor avant de basculer en background.
        let snapshot = devices
        let key = encryptionKey
        let url = storageURL

        Task.detached(priority: .utility) {
            do {
                guard let key else {
                    throw AppError.encryptionError("Clé de chiffrement absente — sauvegarde WoL annulée")
                }
                let encoder = JSONEncoder()
                encoder.outputFormatting = .prettyPrinted
                encoder.dateEncodingStrategy = .iso8601
                let jsonData = try encoder.encode(snapshot)
                let dataToWrite = try EncryptionService.encrypt(jsonData, key: key, aad: url.path.data(using: .utf8))
                try dataToWrite.write(to: url, options: .atomic)
            } catch {
                ResoLogger.scanner.error("WoL — échec sauvegarde : \(error.localizedDescription)")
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
                    ResoLogger.scanner.warning("WoLStore.load: clé de chiffrement absente, chargement ignoré")
                    return
                }
                jsonData = try EncryptionService.decrypt(rawData, key: key, aad: storageURL.path.data(using: .utf8))
            } else {
                jsonData = rawData
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            devices = try decoder.decode([WoLDevice].self, from: jsonData)

            if !EncryptionService.isEncrypted(rawData), encryptionKey != nil {
                save()
            }
        } catch {
            ResoLogger.scanner.error("WoL — échec chargement : \(error.localizedDescription)")
        }
    }
}
