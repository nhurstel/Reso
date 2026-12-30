import Foundation

// MARK: - PasswordViewModel
// Choix de l'utilisateur : saisir le mot de passe quand macOS l'exige, ou installer le service.

@MainActor
final class PasswordViewModel: ObservableObject {

    @Published private(set) var status = PrivilegedServiceStatus.notInstalled
    /// Vrai si macOS exige un mot de passe pour changer un réglage réseau sur ce compte.
    @Published private(set) var isPasswordRequired = false
    @Published private(set) var isWorking = false
    @Published private(set) var errorMessage: String?

    private let service: PrivilegedService
    private let checkRequirement: @Sendable () async -> Bool

    init(
        service: PrivilegedService,
        checkRequirement: @escaping @Sendable () async -> Bool = { await RealNetworkSetupExecutor.isPasswordRequired() }
    ) {
        self.service = service
        self.checkRequirement = checkRequirement
    }

    func refresh() async {
        status = await service.status()
        isPasswordRequired = await checkRequirement()
    }

    func install() async {
        await perform(service.install)
    }

    func uninstall() async {
        await perform(service.uninstall)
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
            ResoLogger.privilege.error(error.localizedDescription)
        }
        await refresh()
        isWorking = false
    }
}
