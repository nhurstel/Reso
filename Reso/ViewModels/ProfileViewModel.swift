import Foundation
import Combine
import SwiftUI

// MARK: - ProfileGroup

/// Section of the list. The identifier tells favorites from a group the user would have named "Favorites".
struct ProfileGroup: Identifiable {
    enum Kind: Hashable {
        case favorites, ungrouped
        case named(String)
    }

    let id: Kind
    let profiles: [NetworkProfile]

    /// Empty for profiles without a group.
    var group: String {
        switch id {
        case .favorites:       return String(localized: "Favorites")
        case .ungrouped:       return ""
        case .named(let name): return name
        }
    }
}

// MARK: - ProfileViewModel
// All the profile logic: selection, multiple selection, CRUD, application, import/export.

@MainActor
final class ProfileViewModel: ObservableObject {

    // MARK: - Selection state

    @Published private(set) var selectedProfileID: UUID?
    /// Always read from the store: a copy would stay frozen after a change.
    var selectedProfile: NetworkProfile? {
        get { profileStore.profile(id: selectedProfileID) }
        set { selectedProfileID = newValue?.id }
    }
    @Published var selectedProfiles: Set<UUID> = []
    @Published var showProfileForm: Bool = false
    @Published var profileToEdit: NetworkProfile?
    @Published var searchText: String = ""

    // MARK: - Apply state

    /// Network operation in progress: it designates the button that shows the tick marks.
    enum Operation: Equatable {
        case apply(UUID)
        case renewDHCP(interface: String)
        case setAddress(interface: String)
        case flushDNS
    }

    @Published private(set) var operation: Operation?
    var isApplying: Bool { operation != nil }
    @Published private(set) var applyError: String?
    @Published private(set) var applySuccess: String?

    /// Profiles matching the current configuration, one at most per interface.
    @Published private(set) var activeProfileIDs: Set<UUID> = []

    /// Import read and checked, waiting for confirmation.
    @Published var pendingImport: ProfileImport.Preview?
    struct PendingExport {
        let profiles: [NetworkProfile]
        /// Message shown once the file is saved.
        let feedback: String
    }
    /// Export waiting for confirmation.
    @Published var pendingExport: PendingExport?
    private var feedbackTask: Task<Void, Never>?

    // MARK: - Services

    let profileStore: ProfileStore
    let historyStore: HistoryStore
    private let applier: NetworkApplier
    private let networkService: NetworkService

    // MARK: - Combine

    private var cancellables: Set<AnyCancellable> = []

    // MARK: - Init

    init(profileStore: ProfileStore, historyStore: HistoryStore, applier: NetworkApplier, networkService: NetworkService) {
        self.profileStore = profileStore
        self.historyStore = historyStore
        self.applier = applier
        self.networkService = networkService
        setupFilterPipeline()
        setupActivePipeline()
    }

    // MARK: - Filtered / Grouped

    @Published private(set) var filteredProfiles: [NetworkProfile] = []
    @Published private(set) var groupedProfiles: [ProfileGroup] = []

    private func setupActivePipeline() {
        Publishers.CombineLatest3(networkService.$interfaces, profileStore.$items, historyStore.$items)
            .map { interfaces, profiles, history in
                ActiveProfiles.ids(profiles: profiles, interfaces: interfaces, history: history)
            }
            .removeDuplicates()
            .assign(to: &$activeProfileIDs)
    }

    private func setupFilterPipeline() {
        Publishers.CombineLatest3(profileStore.$items, profileStore.groupStore.$items, $searchText)
            .map { profiles, storedGroups, searchText -> ([NetworkProfile], [ProfileGroup]) in
                let names = ProfileStore.groupNames(stored: storedGroups, profiles: profiles)
                guard !searchText.isEmpty else {
                    return (profiles, Self.sections(of: profiles, groups: names, showsEmpty: true))
                }
                let filtered = profiles.filter {
                    $0.name.localizedCaseInsensitiveContains(searchText)
                    || $0.interfaceDisplayName.localizedCaseInsensitiveContains(searchText)
                    || $0.ipAddress.contains(searchText)
                    || $0.groupName.localizedCaseInsensitiveContains(searchText)
                }
                return (filtered, Self.sections(of: filtered, groups: names, showsEmpty: false))
            }
            .sink { [weak self] filtered, sections in
                self?.filteredProfiles = filtered
                self?.groupedProfiles = sections
            }
            .store(in: &cancellables)
    }

    /// In the chosen order. A favorite stays in its group, in its place.
    /// - Parameter showsEmpty: false during a search, which only shows its results.
    private nonisolated static func sections(
        of profiles: [NetworkProfile], groups: [String], showsEmpty: Bool
    ) -> [ProfileGroup] {
        let byGroup = Dictionary(grouping: profiles, by: \.groupName)
        let ungrouped = byGroup[""] ?? []
        let sections = [ProfileGroup(id: .favorites, profiles: ungrouped.filter(\.isFavorite))]
            + groups.map { ProfileGroup(id: .named($0), profiles: byGroup[$0] ?? []) }
            + [ProfileGroup(id: .ungrouped, profiles: ungrouped.filter { !$0.isFavorite })]
        return sections.filter { section in
            guard section.profiles.isEmpty else { return true }
            // "No group", even empty, lets a profile be dragged out of its group.
            return showsEmpty && section.id != .favorites && !groups.isEmpty
        }
    }

    func toggleFavorite(_ profile: NetworkProfile) {
        profileStore.toggleFavorite(profile)
    }

    // MARK: - CRUD

    /// Group suggested in the form of a new profile.
    private(set) var newProfileGroup = ""

    func addProfile() { addProfile(in: "") }

    func addProfile(in group: String) {
        newProfileGroup = group
        profileToEdit = nil
        showProfileForm = true
    }

    func editProfile(_ profile: NetworkProfile) {
        profileToEdit = profile
        showProfileForm = true
    }

    func saveProfile(_ profile: NetworkProfile) {
        if profileStore.profiles.contains(where: { $0.id == profile.id }) {
            profileStore.update(profile)
        } else {
            profileStore.add(profile)
        }
        showProfileForm = false
        selectedProfile = profile
        showFeedback(String(localized: "Profile “\(profile.name)” saved"))
    }

    func deleteProfile(_ profile: NetworkProfile) {
        if selectedProfile?.id == profile.id { selectedProfile = nil }
        selectedProfiles.remove(profile.id)
        profileStore.delete(profile)
        showFeedback(String(localized: "Profile “\(profile.name)” deleted"))
    }

    func duplicateProfile(_ profile: NetworkProfile) {
        profileStore.duplicate(profile)
        showFeedback(String(localized: "Profile “\(profile.name)” duplicated"))
    }

    // MARK: - Multi-selection

    var selectedProfileObjects: [NetworkProfile] {
        profileStore.profiles.filter { selectedProfiles.contains($0.id) }
    }

    func toggleProfileSelection(_ profile: NetworkProfile, extend: Bool) {
        if extend {
            if selectedProfiles.contains(profile.id) {
                selectedProfiles.remove(profile.id)
                if selectedProfile?.id == profile.id {
                    selectedProfile = selectedProfileObjects.last
                }
            } else {
                selectedProfiles.insert(profile.id)
                selectedProfile = profile
            }
        } else {
            selectedProfiles = [profile.id]
            selectedProfile = profile
        }
    }

    /// - Parameter visible: displayed profiles, in list order. Those of a collapsed group
    ///   are not included: they must not be selected, hence deleted, without the user knowing.
    func selectRange(to profile: NetworkProfile, in visible: [NetworkProfile]? = nil) {
        let allProfiles = visible ?? groupedProfiles.flatMap(\.profiles)
        guard let targetIdx = allProfiles.firstIndex(where: { $0.id == profile.id }) else { return }

        let anchorIdx: Int
        if let current = selectedProfile,
           let idx = allProfiles.firstIndex(where: { $0.id == current.id }) {
            anchorIdx = idx
        } else {
            anchorIdx = targetIdx
        }

        let range = min(anchorIdx, targetIdx)...max(anchorIdx, targetIdx)
        for i in range {
            selectedProfiles.insert(allProfiles[i].id)
        }
        selectedProfile = profile
    }

    func deleteSelectedProfiles() {
        let ids = selectedProfiles
        selectedProfile = nil
        selectedProfiles.removeAll()
        profileStore.delete(ids: ids)
        showFeedback(String(localized: "\(ids.count) profiles deleted"))
    }

    // MARK: - Apply

    func applyProfile(_ profile: NetworkProfile) {
        perform(.apply(profile.id), success: String(localized: "Profile “\(profile.name)” applied")) { [self] in
            do {
                try await applier.apply(profile)
                historyStore.record(profile: profile, success: true)
            } catch {
                historyStore.record(profile: profile, success: false, errorMessage: error.localizedDescription)
                throw error
            }
        }
    }

    func renewDHCP(interface: NetworkInterface) {
        perform(
            .renewDHCP(interface: interface.bsdName),
            success: interface.ipv4Method == .dhcp
                ? String(localized: "DHCP lease of “\(interface.displayName)” renewed") : String(localized: "“\(interface.displayName)” switched to DHCP")
        ) { [self] in
            try await applier.renewDHCP(for: interface)
        }
    }

    func setAddress(_ settings: AddressSettings, interface: NetworkInterface) {
        perform(
            .setAddress(interface: interface.bsdName),
            success: String(localized: "Address of “\(interface.displayName)” changed")
        ) { [self] in
            try await applier.setAddress(settings, for: interface)
        }
    }

    /// A single network operation at a time; the result is always shown.
    private func perform(
        _ operation: Operation, success: String, _ action: @escaping @MainActor () async throws -> Void
    ) {
        guard !isApplying else { return }
        self.operation = operation
        dismissFeedback()
        Task {
            do {
                try await action()
                networkService.refresh()
                ResoLogger.apply.info("\(success)")
                showFeedback(success)
            } catch {
                ResoLogger.apply.error("Failed: \(error.localizedDescription)")
                showError(error.localizedDescription)
            }
            self.operation = nil
        }
    }

    // MARK: - Saving an interface as a profile

    func saveAsProfile(_ selectedInterface: NetworkInterface?) {
        guard let iface = selectedInterface ?? networkService.suggestedInterface else {
            showError(String(localized: "Could not save: no active interface. Connect an interface, then try again."))
            return
        }
        let name = "\(iface.displayName) \(Measure.tableDate(Date()))"
        let profile = NetworkProfile.snapshot(from: iface, named: name)
        profileStore.add(profile)
        toggleProfileSelection(profile, extend: false)
        ResoLogger.profiles.info("Interface saved as profile: \(name)")
        showFeedback(String(localized: "Interface “\(iface.displayName)” saved as profile “\(name)”"))
    }

    // MARK: - Groups

    /// Group being created or edited.
    struct GroupDraft: Identifiable {
        let id = UUID()
        /// Current name; nil for a new group.
        let original: String?
        var name: String
        var members: Set<UUID>

        /// A name already in use would merge two groups without warning.
        func nameError(existing: [String]) -> String? {
            let isTaken = existing.contains {
                $0 != original && $0.localizedCaseInsensitiveCompare(name.trimmed) == .orderedSame
            }
            return isTaken ? String(localized: "This group already exists. Enter another name.") : nil
        }

        func isValid(existing: [String]) -> Bool {
            !name.trimmed.isEmpty && nameError(existing: existing) == nil
        }
    }

    @Published var groupDraft: GroupDraft?

    /// The given profiles are checked in advance.
    func createGroup(with profiles: Set<UUID> = []) {
        groupDraft = GroupDraft(original: nil, name: "", members: profiles)
    }

    func editGroup(_ name: String) {
        groupDraft = GroupDraft(
            original: name, name: name, members: Set(profileStore.profiles(for: name).map(\.id)))
    }

    func saveGroup(_ draft: GroupDraft) {
        guard draft.isValid(existing: profileStore.groupNames) else { return }
        let name = draft.name.trimmed
        if let original = draft.original {
            profileStore.replaceGroup(original, with: name, members: draft.members)
        } else {
            profileStore.addGroup(name)
            if !draft.members.isEmpty { profileStore.move(draft.members, to: name) }
        }
        groupDraft = nil
        showFeedback(String(localized: "Group “\(name)” saved"))
    }

    /// The profiles are kept, without a group.
    func deleteGroup(_ name: String) {
        profileStore.deleteGroup(name)
        showFeedback(String(localized: "Group “\(name)” deleted"))
    }

    /// A profile that belongs to a multiple selection brings the whole selection along.
    func movedIDs(with profile: NetworkProfile) -> Set<UUID> {
        selectedProfiles.count > 1 && selectedProfiles.contains(profile.id) ? selectedProfiles : [profile.id]
    }

    func move(_ ids: Set<UUID>, to group: String) {
        profileStore.move(ids, to: group)
        showFeedback(String(localized: "\(ids.count) profiles moved"))
    }

    /// Drops profiles in a section, next to `target` or at the end. They stay where they
    /// were dropped: "Favorites" adds them to the favorites, "No group" removes them.
    func drop(_ ids: Set<UUID>, in section: ProfileGroup.Kind, near target: UUID? = nil, after: Bool = false) {
        switch section {
        case .favorites:       profileStore.move(ids, to: "", isFavorite: true, near: target, after: after)
        case .ungrouped:       profileStore.move(ids, to: "", isFavorite: false, near: target, after: after)
        case .named(let name): profileStore.move(ids, to: name, near: target, after: after)
        }
    }

    // MARK: - Import / Export

    func exportAllProfiles() {
        export(profileStore.profiles, feedback: String(localized: "\(profileStore.profiles.count) profiles exported"))
    }

    func exportProfile(_ profile: NetworkProfile) {
        export([profile], feedback: String(localized: "Profile “\(profile.name)” exported"))
    }

    /// The file is not encrypted: every export waits for the confirmation of the user.
    private func export(_ profiles: [NetworkProfile], feedback: String) {
        guard !profiles.isEmpty else { return }
        pendingExport = PendingExport(profiles: profiles, feedback: feedback)
    }

    func confirmExport() {
        guard let export = pendingExport else { return }
        pendingExport = nil
        do {
            if try ProfileImportExport.exportProfiles(export.profiles) { showFeedback(export.feedback) }
        } catch {
            showError(String(localized: "Export failed: \(error.localizedDescription)"))
        }
    }

    func importProfiles() {
        do {
            if let data = try ProfileImportExport.chooseFile() { previewImport(data) }
        } catch {
            showError(String(localized: "Import failed: \(error.localizedDescription)"))
        }
    }

    /// Checks the file without adding anything: the user confirms afterwards.
    func previewImport(_ data: Data) {
        do {
            let names = networkService.interfaces.map { ($0.bsdName, $0.displayName) }
            pendingImport = try ProfileImport.read(data, localNames: Dictionary(names) { first, _ in first })
        } catch {
            ResoLogger.profiles.error("Import failed: \(error.localizedDescription)")
            showError(String(localized: "Import failed: no Reso profile in this file. Select a .resoprofile or .json file."))
        }
    }

    func confirmImport() {
        guard let preview = pendingImport else { return }
        pendingImport = nil
        profileStore.add(contentsOf: preview.profiles)
        showFeedback(String(localized: "\(preview.profiles.count) profiles imported"))
    }

    // MARK: - DNS Flush

    func flushDNS() {
        perform(.flushDNS, success: String(localized: "DNS cache flushed")) { [self] in try await applier.flushDNS() }
    }

    // MARK: - Report

    /// From the Help menu: the result appears in the main window.
    func exportReport(logs: [DebugConsoleService.LogEntry]) {
        do {
            if try BugReporter.export(logs: logs) { showFeedback(String(localized: "Bug report exported")) }
        } catch {
            showError(String(localized: "Export failed: \(error.localizedDescription)"))
        }
    }

    // MARK: - Feedback

    /// What was done, and the time. A success disappears by itself.
    private func showFeedback(_ message: String) {
        dismissFeedback()
        applySuccess = String(localized: "\(message) at \(Measure.time(Date()))")
        feedbackTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { applySuccess = nil }
        }
    }

    /// An error stays visible until it is dismissed.
    private func showError(_ message: String) {
        dismissFeedback()
        applyError = message
    }

    func dismissFeedback() {
        feedbackTask?.cancel()
        applySuccess = nil
        applyError = nil
    }
}
