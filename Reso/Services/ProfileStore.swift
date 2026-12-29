import Combine
import Foundation

// MARK: - ProfileStore
// Profils réseau, persistés chiffrés dans profiles.resodb.

@MainActor
final class ProfileStore: EncryptedStore<NetworkProfile> {

    var profiles: [NetworkProfile] { items }

    /// Noms des groupes, dans l'ordre choisi, vides compris (groups.resodb).
    let groupStore: EncryptedStore<String>
    private var groupChanges: AnyCancellable?

    init(storage: StorageLocation) {
        groupStore = EncryptedStore(name: "groups", storage: storage)
        super.init(name: "profiles", storage: storage)
        // Les vues n'observent que ce magasin.
        groupChanges = groupStore.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    override func flush() {
        super.flush()
        groupStore.flush()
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
        add(copy)
    }

    func toggleFavorite(_ profile: NetworkProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        mutate { $0[index].isFavorite.toggle() }
    }

    // MARK: - Groupes
    // Chaque profil porte le nom de son groupe. `groupStore` y ajoute l'ordre et les groupes vides :
    // sans ce fichier, aucun profil n'est perdu ni déplacé.

    var groupNames: [String] { Self.groupNames(stored: groupStore.items, profiles: profiles) }

    /// Groupes enregistrés, puis ceux que seuls des profils mentionnent (import, ancienne version), triés.
    nonisolated static func groupNames(stored: [String], profiles: [NetworkProfile]) -> [String] {
        stored + Set(profiles.map(\.groupName)).subtracting(stored + [""])
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Un groupe est enregistré avant de perdre son dernier profil : il reste alors, vide.
    override func mutate(_ change: (inout [NetworkProfile]) -> Void) {
        setGroups(groupNames)
        super.mutate(change)
        setGroups(groupNames)
    }

    private func setGroups(_ names: [String]) {
        guard names != groupStore.items else { return }
        groupStore.mutate { $0 = names }
    }

    func addGroup(_ name: String) {
        guard !name.isEmpty, !groupNames.contains(name) else { return }
        setGroups(groupNames + [name])
    }

    /// Les profils du groupe sont conservés, sans groupe.
    func deleteGroup(_ name: String) {
        if !profiles(for: name).isEmpty {
            mutate { profiles in
                for index in profiles.indices where profiles[index].groupName == name { profiles[index].groupName = "" }
            }
        }
        setGroups(groupNames.filter { $0 != name })
    }

    /// Donne au groupe `name` son nouveau nom, à la même place, et exactement les profils `members`.
    func replaceGroup(_ name: String, with newName: String, members: Set<UUID>) {
        let names = groupNames.map { $0 == name ? newName : $0 }
        mutate { profiles in
            for index in profiles.indices {
                if members.contains(profiles[index].id) {
                    profiles[index].groupName = newName
                } else if profiles[index].groupName == name {
                    profiles[index].groupName = ""
                }
            }
        }
        setGroups(names)
    }

    /// Place le groupe `name` avant ou après `target`.
    func moveGroup(_ name: String, near target: String, after: Bool) {
        var names = groupNames
        guard name != target, let from = names.firstIndex(of: name) else { return }
        names.remove(at: from)
        guard let index = names.firstIndex(of: target) else { return }
        names.insert(name, at: after ? index + 1 : index)
        setGroups(names)
    }

    /// Range les profils `ids` dans `group`. Un nom vide les sort de leur groupe.
    /// - Parameters:
    ///   - isFavorite: nil pour ne pas y toucher.
    ///   - target: profil voisin ; nil pour les placer à la fin.
    func move(
        _ ids: Set<UUID>, to group: String, isFavorite: Bool? = nil, near target: UUID? = nil, after: Bool = false
    ) {
        if let target, ids.contains(target) { return }
        mutate { profiles in
            let moved = profiles.filter { ids.contains($0.id) }.map { profile in
                var copy = profile
                copy.groupName = group
                if let isFavorite { copy.isFavorite = isFavorite }
                return copy
            }
            profiles.removeAll { ids.contains($0.id) }
            let index = profiles.firstIndex { $0.id == target }.map { after ? $0 + 1 : $0 }
            profiles.insert(contentsOf: moved, at: index ?? profiles.endIndex)
        }
    }

    // MARK: - Lecture

    func profile(id: UUID?) -> NetworkProfile? {
        profiles.first { $0.id == id }
    }

    var favoriteProfiles: [NetworkProfile] {
        profiles.filter { $0.isFavorite }
    }

    func profiles(for group: String) -> [NetworkProfile] {
        profiles.filter { $0.groupName == group }
    }

    func profilesForInterface(_ interfaceName: String) -> [NetworkProfile] {
        profiles.filter { $0.interfaceName == interfaceName }
    }
}
