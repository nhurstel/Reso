import Foundation
import Combine
import SwiftUI

// MARK: - ProfileViewModel
// Gère toute la logique profil : sélection, multi-sélection, CRUD, application, import/export.

@MainActor
final class ProfileViewModel: ObservableObject {

    // MARK: - Selection state

    @Published var selectedProfile: NetworkProfile?
    @Published var selectedProfiles: Set<UUID> = []
    @Published var showProfileForm: Bool = false
    @Published var profileToEdit: NetworkProfile?
    @Published var searchText: String = ""

    // MARK: - Apply state

    @Published var isApplying: Bool = false
    @Published var applyError: String?
    @Published var applySuccess: String?

    /// UUID du profil actif détecté : correspond au dernier profil appliqué,
    /// ou au profil statique dont l'IP correspond à l'interface active.
    @Published private(set) var activeProfileID: UUID?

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

    @Published var filteredProfiles: [NetworkProfile] = []
    @Published var groupedProfiles: [(group: String, profiles: [NetworkProfile])] = []

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd/MM HH:mm"
        return f
    }()

    /// Détecte le profil actif : profil statique dont l'IP correspond à une interface active,
    /// ou dernier profil explicitement appliqué (DHCP ou autre).
    private func setupActivePipeline() {
        Publishers.CombineLatest(networkService.$interfaces, profileStore.$profiles)
            .map { interfaces, profiles -> UUID? in
                let activeIPs = Set(interfaces.compactMap { $0.isActive ? $0.ipv4Address : nil })
                return profiles.first { p in
                    p.ipMode == .staticIP && activeIPs.contains(p.ipAddress)
                }?.id
            }
            .assign(to: &$activeProfileID)
    }

    private func setupFilterPipeline() {
        Publishers.CombineLatest(profileStore.$profiles, $searchText)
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

    private static func buildGroupedProfiles(from profiles: [NetworkProfile]) -> [(group: String, profiles: [NetworkProfile])] {
        let favorites = profiles.filter { $0.isFavorite }
        let rest = profiles.filter { !$0.isFavorite }
        let ungrouped = rest.filter { $0.groupName.isEmpty }
        let grouped = Dictionary(grouping: rest.filter { !$0.groupName.isEmpty }) { $0.groupName }

        var result: [(String, [NetworkProfile])] = []
        if !favorites.isEmpty { result.append(("Favoris", favorites)) }
        if !ungrouped.isEmpty { result.append(("", ungrouped)) }
        for key in grouped.keys.sorted() {
            if let profiles = grouped[key] {
                result.append((key, profiles))
            }
        }
        return result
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
        let toDelete = selectedProfileObjects
        selectedProfile = nil
        selectedProfiles.removeAll()
        for profile in toDelete {
            profileStore.delete(profile)
        }
    }

    // MARK: - Apply

    func applyProfile(_ profile: NetworkProfile) {
        guard !isApplying else { return }
        isApplying = true
        applyError = nil
        applySuccess = nil

        Task {
            do {
                try await applier.apply(profile)
                applySuccess = "'\(profile.name)' appliqué"
                activeProfileID = profile.id
                historyStore.record(profile: profile, success: true)
                networkService.refresh()
                ResoLogger.log(ResoLogger.apply, category: "apply", level: .info, "Profil appliqué : \(profile.name)")
            } catch {
                applyError = error.localizedDescription
                historyStore.record(profile: profile, success: false, errorMessage: error.localizedDescription)
                ResoLogger.log(ResoLogger.apply, category: "apply", level: .error, "Échec : \(error.localizedDescription)")
            }
            isApplying = false

            try? await Task.sleep(for: .seconds(3))
            applySuccess = nil
            applyError = nil
        }
    }

    // MARK: - Snapshot

    func snapshotCurrentInterface(_ selectedInterface: NetworkInterface?) {
        guard let iface = selectedInterface ?? networkService.interfaces.first(where: { $0.isActive }) else {
            showFeedback("Aucune interface active à capturer")
            return
        }
        let name = "Snapshot \(iface.displayName) \(formattedNow())"
        let profile = NetworkProfile.snapshot(from: iface, named: name)
        profileStore.add(profile)
        selectedProfile = profile
        ResoLogger.log(ResoLogger.profiles, category: "profiles", level: .info, "Snapshot créé : \(name)")
        showFeedback("Snapshot '\(iface.displayName)' créé")
    }

    // MARK: - Import / Export

    func exportAllProfiles() {
        let profiles = profileStore.profiles
        guard !profiles.isEmpty else { return }
        if ProfileImportExport.exportProfiles(profiles) {
            showFeedback("'\(profiles.count) profil(s) exporté(s)'")
        }
    }

    func exportProfile(_ profile: NetworkProfile) {
        if ProfileImportExport.exportProfiles([profile]) {
            showFeedback("'\(profile.name)' exporté")
        }
    }

    func importProfiles() {
        guard let imported = ProfileImportExport.importProfiles() else { return }
        for profile in imported {
            profileStore.add(profile)
        }
        showFeedback("\(imported.count) profil(s) importé(s)")
    }

    // MARK: - DHCP Renew

    func renewDHCP(interface: NetworkInterface) {
        guard !isApplying else { return }
        isApplying = true
        applyError = nil
        applySuccess = nil

        Task {
            do {
                try await applier.renewDHCP(for: interface)
                applySuccess = "DHCP renouvelé sur \(interface.displayName)"
                networkService.refresh()
                ResoLogger.log(ResoLogger.apply, category: "apply", level: .info, "DHCP renouvelé : \(interface.bsdName)")
            } catch {
                applyError = error.localizedDescription
                ResoLogger.log(ResoLogger.apply, category: "apply", level: .error, "Échec DHCP renew : \(error.localizedDescription)")
            }
            isApplying = false

            try? await Task.sleep(for: .seconds(3))
            applySuccess = nil
            applyError = nil
        }
    }

    // MARK: - DNS Flush

    func flushDNS() {
        Task {
            do {
                try await applier.flushDNS()
                ResoLogger.log(ResoLogger.apply, category: "apply", level: .info, "Cache DNS vidé")
                showFeedback("Cache DNS vidé")
            } catch {
                applyError = error.localizedDescription
            }
        }
    }

    // MARK: - Helpers

    private func showFeedback(_ message: String) {
        applySuccess = message
        Task {
            try? await Task.sleep(for: .seconds(2))
            applySuccess = nil
        }
    }

    private func formattedNow() -> String {
        Self.dateFormatter.string(from: Date())
    }
}
