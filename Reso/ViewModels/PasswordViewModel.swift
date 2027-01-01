import Foundation

// MARK: - PasswordViewModel
// Choice of the user: enter the password when macOS requires it, or install the service.

@MainActor
final class PasswordViewModel: ObservableObject {

    @Published private(set) var status = PrivilegedServiceStatus.notInstalled
    /// True if macOS requires a password to change a network setting on this account.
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
            // Prompt cancelled by the user
        } catch {
            errorMessage = error.localizedDescription
            ResoLogger.privilege.error(error.localizedDescription)
        }
        await refresh()
        isWorking = false
    }
}
