import Foundation

// MARK: - PrivilegeViewModel
// Gère la configuration des privilèges admin : sudoers, mode d'exécution.

@MainActor
final class PrivilegeViewModel: ObservableObject {

    // MARK: - Published state

    @Published var isSudoersConfigured: Bool = false
    @Published var showSudoersSetupBanner: Bool = false
    @Published var isSettingUpSudoers: Bool = false

    // MARK: - Dependencies

    private let applier: NetworkApplier

    // MARK: - Computed

    var needsPrivilegeSetup: Bool {
        !isSudoersConfigured
    }

    var privilegeMode: ExecutionMode {
        applier.currentMode
    }

    // MARK: - Init

    init(applier: NetworkApplier) {
        self.applier = applier
        checkPrivilegeStatus()
    }

    // MARK: - Actions

    func setupSudoers(onSuccess: ((String) -> Void)? = nil, onError: ((String) -> Void)? = nil) {
        guard !isSettingUpSudoers else { return }
        isSettingUpSudoers = true

        Task {
            do {
                try await SudoersManager.install()
                isSudoersConfigured = true
                showSudoersSetupBanner = false
                applier.invalidateSudoCache()
                ResoLogger.log(ResoLogger.privilege, category: "privilege", level: .info, "Sudoers configuré avec succès")
                onSuccess?("Configuration terminée — plus de prompt admin !")
            } catch AppError.privilegeRequired {
                // Utilisateur a annulé
            } catch {
                onError?(error.localizedDescription)
            }
            isSettingUpSudoers = false
        }
    }

    func removeSudoers(onSuccess: (() -> Void)? = nil, onError: ((String) -> Void)? = nil) {
        Task {
            do {
                try await SudoersManager.uninstall()
                isSudoersConfigured = false
                applier.invalidateSudoCache()
                ResoLogger.log(ResoLogger.privilege, category: "privilege", level: .info, "Sudoers supprimé")
                onSuccess?()
            } catch {
                onError?(error.localizedDescription)
            }
        }
    }

    func dismissSudoersSetup() {
        showSudoersSetupBanner = false
    }

    // MARK: - Private

    private func checkPrivilegeStatus() {
        isSudoersConfigured = SudoersManager.isConfigured
        if !isSudoersConfigured {
            showSudoersSetupBanner = true
        }
    }
}
