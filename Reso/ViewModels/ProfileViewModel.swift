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

    @Published private(set) var isApplying = false
    @Published private(set) var applyError: String?
    @Published private(set) var applySuccess: String?

    /// Profils correspondant à la configuration actuelle, un au plus par interface.
    @Published private(set) var activeProfileIDs: Set<UUID> = []

    /// Import lu et vérifié, en attente de confirmation.
    @Published var pendingImport: ProfileImport.Preview?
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

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd/MM HH:mm"
        return f
    }()

    private func setupActivePipeline() {
        Publishers.CombineLatest3(networkService.$interfaces, profileStore.$items, historyStore.$items)
            .map { interfaces, profiles, history in
                ActiveProfiles.ids(profiles: profiles, interfaces: interfaces, history: history)
            }
            .removeDuplicates()
            .assign(to: &$activeProfileIDs)
    }

    private func setupFilterPipeline() {
        Publishers.CombineLatest(profileStore.$items, $searchText)
            .map { profiles, searchText -> [NetworkProfile] in
                guard !searchText.isEmpty else { return profiles }
                return profiles.filter {
                    $0.name.localizedCaseInsensitiveContains(searchText)
                    || $0.interfaceDisplayName.localizedCaseInsensitiveContains(searchText)
                    || $0.ipAddress.contains(searchText)
                    || $0.groupName.localizedCaseInsensitiveContains(searchText)
                }
            }
            .sink { [weak self] filtered in
                guard let self else { return }
                self.filteredProfiles = filtered
                self.groupedProfiles = Self.buildGroupedProfiles(from: filtered)
            }
            .store(in: &cancellables)
    }

    private static func buildGroupedProfiles(from profiles: [NetworkProfile]) -> [ProfileGroup] {
        let rest = Dictionary(grouping: profiles.filter { !$0.isFavorite }, by: \.groupName)
        let sections = [
            ProfileGroup(id: .favorites, profiles: profiles.filter(\.isFavorite)),
            ProfileGroup(id: .ungrouped, profiles: rest[""] ?? []),
        ] + rest.keys.filter { !$0.isEmpty }.sorted().map { ProfileGroup(id: .named($0), profiles: rest[$0] ?? []) }
        return sections.filter { !$0.profiles.isEmpty }
    }

    func toggleFavorite(_ profile: NetworkProfile) {
        profileStore.toggleFavorite(profile)
    }

    // MARK: - CRUD

    func addProfile() {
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
    }

    func deleteProfile(_ profile: NetworkProfile) {
        if selectedProfile?.id == profile.id { selectedProfile = nil }
        selectedProfiles.remove(profile.id)
        profileStore.delete(profile)
    }

    func duplicateProfile(_ profile: NetworkProfile) {
        profileStore.duplicate(profile)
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

    func selectRange(to profile: NetworkProfile) {
        let allProfiles = filteredProfiles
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
    }

    // MARK: - Apply

    func applyProfile(_ profile: NetworkProfile) {
        perform(success: "Profil « \(profile.name) » appliqué") { [self] in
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
        perform(success: "Bail DHCP renouvelé sur \(interface.displayName)") { [self] in
            try await applier.renewDHCP(for: interface)
        }
    }

    /// Une seule opération réseau à la fois ; le résultat est toujours affiché.
    private func perform(success: String, _ operation: @escaping @MainActor () async throws -> Void) {
        guard !isApplying else { return }
        isApplying = true
        dismissFeedback()
        Task {
            do {
                try await operation()
                networkService.refresh()
                ResoLogger.apply.info("\(success)")
                showFeedback(success)
            } catch {
                ResoLogger.apply.error("Échec : \(error.localizedDescription)")
                showError(error.localizedDescription)
            }
            isApplying = false
        }
    }

    // MARK: - Snapshot

    func snapshotCurrentInterface(_ selectedInterface: NetworkInterface?) {
        guard let iface = selectedInterface ?? networkService.primaryInterface else {
            showError("Aucune interface active. Connecter une interface avant la capture.")
            return
        }
        let name = "Capture \(iface.displayName) \(formattedNow())"
        let profile = NetworkProfile.snapshot(from: iface, named: name)
        profileStore.add(profile)
        selectedProfile = profile
        ResoLogger.profiles.info("Snapshot créé : \(name)")
        showFeedback("Configuration capturée : \(iface.displayName)")
    }

    // MARK: - Import / Export

    func exportAllProfiles() {
        export(profileStore.profiles, feedback: "Profils exportés : \(profileStore.profiles.count)")
    }

    func exportProfile(_ profile: NetworkProfile) {
        export([profile], feedback: "Profil « \(profile.name) » exporté")
    }

    private func export(_ profiles: [NetworkProfile], feedback: String) {
        guard !profiles.isEmpty else { return }
        do {
            if try ProfileImportExport.exportProfiles(profiles) { showFeedback(feedback) }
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
            showError("Fichier non reconnu : aucun profil Reso lisible. Sélectionner un fichier .resoprofile ou .json.")
        }
    }

    func confirmImport() {
        guard let preview = pendingImport else { return }
        pendingImport = nil
        profileStore.add(contentsOf: preview.profiles)
        showFeedback("Profils importés : \(preview.profiles.count)")
    }

    // MARK: - DNS Flush

    func flushDNS() {
        perform(success: "Cache DNS vidé") { [self] in try await applier.flushDNS() }
    }

    // MARK: - Feedback

    /// Un succès s'efface seul.
    private func showFeedback(_ message: String) {
        dismissFeedback()
        applySuccess = message
        feedbackTask = Task {
            try? await Task.sleep(for: .seconds(3))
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

    private func formattedNow() -> String {
        Self.dateFormatter.string(from: Date())
    }
}
