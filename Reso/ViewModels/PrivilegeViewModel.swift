import Foundation

// MARK: - PrivilegeViewModel
// État et installation de l'accès rapide, partagé par la bannière, l'accueil et les Préférences.

@MainActor
final class PrivilegeViewModel: ObservableObject {

    @Published private(set) var status: QuickAccessStatus = .notInstalled
    @Published private(set) var isWorking = false
    @Published private(set) var errorMessage: String?
    @Published private var isBannerDismissed: Bool
    /// Évite d'afficher la bannière avant de connaître l'état réel.
    @Published private var isLoaded = false

    private let quickAccess: QuickAccess
    private let defaults: UserDefaults

    init(quickAccess: QuickAccess, defaults: UserDefaults = .standard) {
        self.quickAccess = quickAccess
        self.defaults = defaults
        isBannerDismissed = defaults.bool(forKey: AppSettings.quickAccessBannerDismissedKey)
    }

    /// Proposée une fois, facultative. Une règle périmée est toujours signalée.
    var showsBanner: Bool {
        guard isLoaded else { return false }
        switch status {
        case .active:       return false
        case .outdated:     return true
        case .notInstalled: return !isBannerDismissed
        }
    }

    func refresh() async {
        status = await quickAccess.status()
        isLoaded = true
    }

    func install(includesProxy: Bool) async {
        await perform { try await self.quickAccess.install(includesProxy) }
    }

    func uninstall() async {
        await perform { try await self.quickAccess.uninstall() }
    }

    func dismissBanner() {
        isBannerDismissed = true
        defaults.set(true, forKey: AppSettings.quickAccessBannerDismissedKey)
    }

    private func perform(_ action: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        do {
            try await action()
        } catch AppError.privilegeRequired {
            // Invite annulée par l'utilisateur
        } catch {
            errorMessage = error.localizedDescription
            ResoLogger.privilege.error("Accès rapide : \(error.localizedDescription)")
        }
        await refresh()
        isWorking = false
    }
}
