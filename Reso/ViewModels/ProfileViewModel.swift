import Foundation
import Combine
import SwiftUI

// MARK: - ProfileGroup

/// Section de la liste. L'identifiant distingue les favoris d'un groupe que l'utilisateur aurait nommé « Favoris ».
struct ProfileGroup: Identifiable {
    enum Kind: Hashable {
        case favorites, ungrouped
        case named(String)
    }

    let id: Kind
    let profiles: [NetworkProfile]

    /// Vide pour les profils sans groupe.
    var group: String {
        switch id {
        case .favorites:       return "Favoris"
        case .ungrouped:       return ""
        case .named(let name): return name
        }
    }
}

// MARK: - ProfileViewModel
// Gère toute la logique profil : sélection, multi-sélection, CRUD, application, import/export.

@MainActor
final class ProfileViewModel: ObservableObject {

    // MARK: - Selection state

    @Published private(set) var selectedProfileID: UUID?
    /// Toujours lu dans le magasin : une copie resterait figée après une modification.
    var selectedProfile: NetworkProfile? {
        get { profileStore.profile(id: selectedProfileID) }
        set { selectedProfileID = newValue?.id }
    }
    @Published var selectedProfiles: Set<UUID> = []
    @Published var showProfileForm: Bool = false
    @Published var profileToEdit: NetworkProfile?
    @Published var searchText: String = ""

    // MARK: - Apply state

    /// Opération réseau en cours : elle désigne le bouton qui affiche les graduations.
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

    /// Profils correspondant à la configuration actuelle, un au plus par interface.
    @Published private(set) var activeProfileIDs: Set<UUID> = []

    /// Import lu et vérifié, en attente de confirmation.
    @Published var pendingImport: ProfileImport.Preview?
    struct PendingExport {
        let profiles: [NetworkProfile]
        /// Message affiché une fois le fichier enregistré.
        let feedback: String
    }
    /// Export en attente de confirmation.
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

    /// Dans l'ordre choisi. Un favori reste dans son groupe, à sa place.
    /// - Parameter showsEmpty: faux pendant une recherche, qui ne montre que ses résultats.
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
            // « Sans groupe », même vide, permet de sortir un profil de son groupe en le glissant.
            return showsEmpty && section.id != .favorites && !groups.isEmpty
        }
    }

    func toggleFavorite(_ profile: NetworkProfile) {
        profileStore.toggleFavorite(profile)
    }

    // MARK: - CRUD

    /// Groupe proposé dans le formulaire d'un nouveau profil.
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
        showFeedback("Profil « \(profile.name) » enregistré")
    }

    func deleteProfile(_ profile: NetworkProfile) {
        if selectedProfile?.id == profile.id { selectedProfile = nil }
        selectedProfiles.remove(profile.id)
        profileStore.delete(profile)
        showFeedback("Profil « \(profile.name) » supprimé")
    }

    func duplicateProfile(_ profile: NetworkProfile) {
        profileStore.duplicate(profile)
        showFeedback("Profil « \(profile.name) » dupliqué")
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

    /// - Parameter visible: profils affichés, dans l'ordre de la liste. Ceux d'un groupe replié
    ///   n'y sont pas : ils ne doivent pas être sélectionnés, donc supprimés, à l'insu de l'utilisateur.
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
        showFeedback(Self.count(ids.count, "supprimé"))
    }

    /// « 1 profil exporté », « 3 profils exportés »
    private static func count(_ count: Int, _ participle: String) -> String {
        count > 1 ? "\(count) profils \(participle)s" : "\(count) profil \(participle)"
    }

    // MARK: - Apply

    func applyProfile(_ profile: NetworkProfile) {
        perform(.apply(profile.id), success: "Profil « \(profile.name) » appliqué") { [self] in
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
                ? "Bail DHCP de « \(interface.displayName) » renouvelé" : "« \(interface.displayName) » passé en DHCP"
        ) { [self] in
            try await applier.renewDHCP(for: interface)
        }
    }

    func setAddress(_ settings: AddressSettings, interface: NetworkInterface) {
        perform(
            .setAddress(interface: interface.bsdName),
            success: "Adresse de « \(interface.displayName) » modifiée"
        ) { [self] in
            try await applier.setAddress(settings, for: interface)
        }
    }

    /// Une seule opération réseau à la fois ; le résultat est toujours affiché.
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
                ResoLogger.apply.error("Échec : \(error.localizedDescription)")
                showError(error.localizedDescription)
            }
            self.operation = nil
        }
    }

    // MARK: - Enregistrer une interface sous un profil

    func saveAsProfile(_ selectedInterface: NetworkInterface?) {
        guard let iface = selectedInterface ?? networkService.suggestedInterface else {
            showError("Enregistrement impossible : aucune interface active. Connecter une interface, puis recommencer.")
            return
        }
        let name = "\(iface.displayName) \(Measure.tableDate(Date()))"
        let profile = NetworkProfile.snapshot(from: iface, named: name)
        profileStore.add(profile)
        toggleProfileSelection(profile, extend: false)
        ResoLogger.profiles.info("Interface enregistrée sous le profil : \(name)")
        showFeedback("Interface « \(iface.displayName) » enregistrée sous le profil « \(name) »")
    }

    // MARK: - Groupes

    /// Groupe en cours de création ou de modification.
    struct GroupDraft: Identifiable {
        let id = UUID()
        /// Nom actuel ; nil pour un nouveau groupe.
        let original: String?
        var name: String
        var members: Set<UUID>

        /// Un nom déjà pris fusionnerait deux groupes sans prévenir.
        func nameError(existing: [String]) -> String? {
            let isTaken = existing.contains {
                $0 != original && $0.localizedCaseInsensitiveCompare(name.trimmed) == .orderedSame
            }
            return isTaken ? "Ce groupe existe déjà. Saisir un autre nom." : nil
        }

        func isValid(existing: [String]) -> Bool {
            !name.trimmed.isEmpty && nameError(existing: existing) == nil
        }
    }

    @Published var groupDraft: GroupDraft?

    /// Les profils indiqués sont cochés d'avance.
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
        showFeedback("Groupe « \(name) » enregistré")
    }

    /// Les profils sont conservés, sans groupe.
    func deleteGroup(_ name: String) {
        profileStore.deleteGroup(name)
        showFeedback("Groupe « \(name) » supprimé")
    }

    /// Un profil qui fait partie d'une sélection multiple entraîne toute la sélection.
    func movedIDs(with profile: NetworkProfile) -> Set<UUID> {
        selectedProfiles.count > 1 && selectedProfiles.contains(profile.id) ? selectedProfiles : [profile.id]
    }

    func move(_ ids: Set<UUID>, to group: String) {
        profileStore.move(ids, to: group)
        showFeedback(Self.count(ids.count, "déplacé"))
    }

    /// Dépose des profils dans une section, à côté de `target` ou à la fin. Ils restent là où on les a
    /// déposés : « Favoris » les ajoute aux favoris, « Sans groupe » les en retire.
    func drop(_ ids: Set<UUID>, in section: ProfileGroup.Kind, near target: UUID? = nil, after: Bool = false) {
        switch section {
        case .favorites:       profileStore.move(ids, to: "", isFavorite: true, near: target, after: after)
        case .ungrouped:       profileStore.move(ids, to: "", isFavorite: false, near: target, after: after)
        case .named(let name): profileStore.move(ids, to: name, near: target, after: after)
        }
    }

    // MARK: - Import / Export

    func exportAllProfiles() {
        export(profileStore.profiles, feedback: Self.count(profileStore.profiles.count, "exporté"))
    }

    func exportProfile(_ profile: NetworkProfile) {
        export([profile], feedback: "Profil « \(profile.name) » exporté")
    }

    /// Le fichier n'est pas chiffré : tout export attend la confirmation de l'utilisateur.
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
            showError("Export impossible : \(error.localizedDescription)")
        }
    }

    func importProfiles() {
        do {
            if let data = try ProfileImportExport.chooseFile() { previewImport(data) }
        } catch {
            showError("Import impossible : \(error.localizedDescription)")
        }
    }

    /// Vérifie le fichier sans rien ajouter : l'utilisateur confirme ensuite.
    func previewImport(_ data: Data) {
        do {
            let names = networkService.interfaces.map { ($0.bsdName, $0.displayName) }
            pendingImport = try ProfileImport.read(data, localNames: Dictionary(names) { first, _ in first })
        } catch {
            ResoLogger.profiles.error("Import échoué : \(error.localizedDescription)")
            showError("Import impossible : aucun profil Reso dans ce fichier. Sélectionner un fichier .resoprofile ou .json.")
        }
    }

    func confirmImport() {
        guard let preview = pendingImport else { return }
        pendingImport = nil
        profileStore.add(contentsOf: preview.profiles)
        showFeedback(Self.count(preview.profiles.count, "importé"))
    }

    // MARK: - DNS Flush

    func flushDNS() {
        perform(.flushDNS, success: "Cache DNS vidé") { [self] in try await applier.flushDNS() }
    }

    // MARK: - Rapport

    /// Depuis le menu Aide : le résultat s'affiche dans la fenêtre principale.
    func exportReport(logs: [DebugConsoleService.LogEntry]) {
        do {
            if try BugReporter.export(logs: logs) { showFeedback("Bug report exporté") }
        } catch {
            showError("Export impossible : \(error.localizedDescription)")
        }
    }

    // MARK: - Feedback

    /// Ce qui est fait, et l'heure. Un succès s'efface seul.
    private func showFeedback(_ message: String) {
        dismissFeedback()
        applySuccess = "\(message) à \(Measure.time(Date()))"
        feedbackTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { applySuccess = nil }
        }
    }

    /// Une erreur reste affichée jusqu'à ce qu'on la ferme.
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
