import Combine
import Foundation

// MARK: - ProfileStore
// Network profiles, stored encrypted in profiles.resodb.

@MainActor
final class ProfileStore: EncryptedStore<NetworkProfile> {

    var profiles: [NetworkProfile] { items }

    /// Group names, in the chosen order, empty ones included (groups.resodb).
    let groupStore: EncryptedStore<String>
    private var groupChanges: AnyCancellable?

    init(storage: StorageLocation) {
        groupStore = EncryptedStore(name: "groups", storage: storage)
        super.init(name: "profiles", storage: storage)
        // Views only observe this store.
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
        ResoLogger.profiles.info("Added: \(newProfiles.map(\.name).joined(separator: ", "))")
    }

    func update(_ profile: NetworkProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else {
            ResoLogger.profiles.error("Profile not found: \(profile.id)")
            return
        }
        var copy = profile
        copy.updatedAt = Date()
        mutate { $0[index] = copy }
        ResoLogger.profiles.info("Profile updated: \(copy.name)")
    }

    func delete(_ profile: NetworkProfile) {
        delete(ids: [profile.id])
    }

    func delete(ids: Set<UUID>) {
        let names = profiles.filter { ids.contains($0.id) }.map(\.name)
        guard !names.isEmpty else { return }
        mutate { $0.removeAll { ids.contains($0.id) } }
        ResoLogger.profiles.info("Deleted: \(names.joined(separator: ", "))")
    }

    func duplicate(_ profile: NetworkProfile) {
        var copy = profile
        copy.id = UUID()
        copy.name = String(localized: "\(profile.name) (copy)")
        copy.createdAt = Date()
        add(copy)
    }

    func toggleFavorite(_ profile: NetworkProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        mutate { $0[index].isFavorite.toggle() }
    }

    // MARK: - Groups
    // Each profile carries the name of its group. `groupStore` adds the order and the empty groups:
    // without this file, no profile is lost or moved.

    var groupNames: [String] { Self.groupNames(stored: groupStore.items, profiles: profiles) }

    /// Saved groups, then those only mentioned by profiles (import, earlier version), sorted.
    nonisolated static func groupNames(stored: [String], profiles: [NetworkProfile]) -> [String] {
        stored + Set(profiles.map(\.groupName)).subtracting(stored + [""])
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// A group is saved before losing its last profile: it then remains, empty.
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

    /// The profiles of the group are kept, without a group.
    func deleteGroup(_ name: String) {
        if !profiles(for: name).isEmpty {
            mutate { profiles in
                for index in profiles.indices where profiles[index].groupName == name { profiles[index].groupName = "" }
            }
        }
        setGroups(groupNames.filter { $0 != name })
    }

    /// Gives the group `name` its new name, in the same place, and exactly the profiles `members`.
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

    /// Places the group `name` before or after `target`.
    func moveGroup(_ name: String, near target: String, after: Bool) {
        var names = groupNames
        guard name != target, let from = names.firstIndex(of: name) else { return }
        names.remove(at: from)
        guard let index = names.firstIndex(of: target) else { return }
        names.insert(name, at: after ? index + 1 : index)
        setGroups(names)
    }

    /// Puts the profiles `ids` in `group`. An empty name takes them out of their group.
    /// - Parameters:
    ///   - isFavorite: nil to leave it unchanged.
    ///   - target: neighboring profile; nil to place them at the end.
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

    // MARK: - Reading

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
