import Foundation
import Combine
import WidgetKit

// MARK: - ProfileStore
// Persistance chiffrée (AES-256-GCM) dans ~/Library/Application Support/Reso/profiles.json
// Migration automatique : les fichiers JSON non chiffrés sont chiffrés au premier load.

@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profiles: [NetworkProfile] = []
    @Published private(set) var groups: [String] = []

    private let storageURL: URL
    private var encryptionKey: Data?

    private static var defaultStorageURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Reso", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("profiles.json")
    }

    /// Init de production.
    convenience init() {
        self.init(storageURL: nil)
    }

    /// Init avec injection d'URL (pour les tests).
    init(storageURL: URL? = nil) {
        self.storageURL = storageURL ?? Self.defaultStorageURL

        // Charger la clé de chiffrement depuis le Keychain
        do {
            encryptionKey = try KeychainService.getOrCreateKey()
        } catch {
            ResoLogger.profiles.error("Clé de chiffrement indisponible : \(error.localizedDescription)")
        }

        // Différer le load pour ne pas publier pendant la construction des vues
        Task { @MainActor [weak self] in
            self?.load()
        }
    }

    // MARK: - CRUD

    func add(_ profile: NetworkProfile) {
        var p = profile
        p.updatedAt = Date()
        profiles.append(p)
        updateGroups()
        save()
        ResoLogger.log(ResoLogger.profiles, category: "profiles", level: .info, "Profil ajouté : \(p.name)")
    }

    func update(_ profile: NetworkProfile) {
        guard let idx = profiles.firstIndex(where: { $0.id == profile.id }) else {
            ResoLogger.profiles.error("Profil introuvable pour update : \(profile.id)")
            return
        }
        var p = profile
        p.updatedAt = Date()
        profiles[idx] = p
        updateGroups()
        save()
        ResoLogger.log(ResoLogger.profiles, category: "profiles", level: .info, "Profil mis à jour : \(p.name)")
    }

    func delete(_ profile: NetworkProfile) {
        profiles.removeAll { $0.id == profile.id }
        updateGroups()
        save()
        ResoLogger.log(ResoLogger.profiles, category: "profiles", level: .info, "Profil supprimé : \(profile.name)")
    }

    func delete(at offsets: IndexSet) {
        profiles.remove(atOffsets: offsets)
        updateGroups()
        save()
    }

    func duplicate(_ profile: NetworkProfile) {
        var copy = profile
        copy.id = UUID()
        copy.name = "\(profile.name) (copie)"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        copy.isDefault = false
        add(copy)
    }

    func setDefault(_ profile: NetworkProfile) {
        for i in profiles.indices {
            profiles[i].isDefault = profiles[i].id == profile.id
        }
        save()
    }

    func toggleFavorite(_ profile: NetworkProfile) {
        guard let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[idx].isFavorite.toggle()
        save()
        publishFavoritesToWidget()
    }

    /// Met à jour les profils favoris dans les données widget.
    func publishFavoritesToWidget() {
        let favs = favoriteProfiles.map {
            WidgetData.FavoriteProfileInfo(
                id: $0.id,
                name: $0.name,
                icon: $0.icon,
                colorName: $0.color,
                interfaceName: $0.interfaceName,
                summary: $0.ipMode == .dhcp ? "DHCP" : ($0.ipAddress.isEmpty ? "Manuel" : $0.ipAddress)
            )
        }
        let current = WidgetDataProvider.load()
        let updated = WidgetData(
            activeInterfaceName: current.activeInterfaceName,
            activeIP: current.activeIP,
            interfaceType: current.interfaceType,
            ssid: current.ssid,
            isConnected: current.isConnected,
            lastUpdated: Date(),
            throughputSamples: current.throughputSamples,
            favoriteProfiles: favs
        )
        WidgetDataProvider.save(updated)
        WidgetCenter.shared.reloadAllTimelines()
    }

    var favoriteProfiles: [NetworkProfile] {
        profiles.filter { $0.isFavorite }
    }

    var defaultProfile: NetworkProfile? {
        profiles.first { $0.isDefault }
    }

    func profiles(for group: String) -> [NetworkProfile] {
        profiles.filter { $0.groupName == group }
    }

    func profilesForInterface(_ interfaceName: String) -> [NetworkProfile] {
        profiles.filter { $0.interfaceName == interfaceName }
    }

    // MARK: - Import / Export

    func exportJSON(_ profiles: [NetworkProfile]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(profiles)
    }

    func importJSON(_ data: Data) throws -> [NetworkProfile] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([NetworkProfile].self, from: data)
    }

    // MARK: - Persistence (chiffrée)

    private func save() {
        // Capturer les valeurs sur MainActor avant de basculer en background.
        let snapshot = profiles
        let key = encryptionKey
        let url = storageURL

        Task.detached(priority: .utility) {
            do {
                guard let key else {
                    throw AppError.encryptionError("Clé de chiffrement absente — sauvegarde annulée")
                }
                let encoder = JSONEncoder()
                encoder.outputFormatting = .prettyPrinted
                encoder.dateEncodingStrategy = .iso8601
                let jsonData = try encoder.encode(snapshot)
                let dataToWrite = try EncryptionService.encrypt(jsonData, key: key, aad: url.path.data(using: .utf8))
                try dataToWrite.write(to: url, options: .atomic)
                ResoLogger.profiles.debug("Profils sauvegardés (chiffré, \(dataToWrite.count) bytes)")
            } catch {
                ResoLogger.profiles.error("Échec sauvegarde profils : \(error.localizedDescription)")
            }
        }
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            ResoLogger.profiles.info("Aucun fichier de profils, démarrage vide")
            return
        }
        do {
            let rawData = try Data(contentsOf: storageURL)

            let jsonData: Data
            if EncryptionService.isEncrypted(rawData) {
                // Fichier chiffré — déchiffrer
                guard let key = encryptionKey else {
                    throw AppError.encryptionError("Clé de chiffrement non disponible pour déchiffrer les profils")
                }
                jsonData = try EncryptionService.decrypt(rawData, key: key, aad: storageURL.path.data(using: .utf8))
            } else {
                // JSON brut — migration automatique vers chiffré
                jsonData = rawData
                ResoLogger.profiles.info("Migration : fichier non chiffré détecté, re-chiffrement au prochain save()")
            }

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            profiles = try decoder.decode([NetworkProfile].self, from: jsonData)
            updateGroups()
            ResoLogger.log(ResoLogger.profiles, category: "profiles", level: .info, "\(self.profiles.count) profils chargés")

            // Si on a chargé du JSON brut et qu'on a une clé, re-sauvegarder chiffré
            if !EncryptionService.isEncrypted(rawData), encryptionKey != nil {
                save()
                ResoLogger.profiles.info("Migration chiffrement effectuée")
            }
        } catch {
            ResoLogger.profiles.error("Échec chargement : \(error.localizedDescription)")
        }
    }

    private func updateGroups() {
        let raw = profiles.map { $0.groupName }.filter { !$0.isEmpty }
        groups = Array(Set(raw)).sorted()
    }
}
