import Foundation

// MARK: - ProfileStore
// Profils réseau, persistés chiffrés dans profiles.resodb.

@MainActor
final class ProfileStore: EncryptedStore<NetworkProfile> {

    var profiles: [NetworkProfile] { items }

    init(storage: StorageLocation) {
        super.init(name: "profiles", storage: storage)
    }

    // MARK: - CRUD

    func add(_ profile: NetworkProfile) {
        add(contentsOf: [profile])
    }

    func add(contentsOf newProfiles: [NetworkProfile]) {
        guard !newProfiles.isEmpty else { return }
        let now = Date()
        mutate { profiles in
            profiles += newProfiles.map { profile in
                var copy = profile
                copy.updatedAt = now
                return copy
            }
        }
        ResoLogger.profiles.info("Ajouté : \(newProfiles.map(\.name).joined(separator: ", "))")
    }

    func update(_ profile: NetworkProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else {
            ResoLogger.profiles.error("Profil introuvable : \(profile.id)")
            return
        }
        var copy = profile
        copy.updatedAt = Date()
        mutate { $0[index] = copy }
        ResoLogger.profiles.info("Profil mis à jour : \(copy.name)")
    }

    func delete(_ profile: NetworkProfile) {
        delete(ids: [profile.id])
    }

    func delete(ids: Set<UUID>) {
        let names = profiles.filter { ids.contains($0.id) }.map(\.name)
        guard !names.isEmpty else { return }
        mutate { $0.removeAll { ids.contains($0.id) } }
        ResoLogger.profiles.info("Supprimé : \(names.joined(separator: ", "))")
    }

    func duplicate(_ profile: NetworkProfile) {
        var copy = profile
        copy.id = UUID()
        copy.name = "\(profile.name) (copie)"
        copy.createdAt = Date()
        copy.isDefault = false
        add(copy)
    }

    func setDefault(_ profile: NetworkProfile) {
        mutate { profiles in
            for index in profiles.indices {
                profiles[index].isDefault = profiles[index].id == profile.id
            }
        }
    }

    func toggleFavorite(_ profile: NetworkProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        mutate { $0[index].isFavorite.toggle() }
    }

    // MARK: - Lecture

    func profile(id: UUID?) -> NetworkProfile? {
        profiles.first { $0.id == id }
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
}
