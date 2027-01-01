import Foundation

// MARK: - LegacyRuleViewModel
// Reports the sudoers rule of an earlier version until it is removed.

@MainActor
final class LegacyRuleViewModel: ObservableObject {

    @Published private(set) var isInstalled: Bool
    @Published private(set) var isWorking = false
    @Published private(set) var errorMessage: String?

    private let rule: LegacySudoersRule

    init(rule: LegacySudoersRule) {
        self.rule = rule
        isInstalled = rule.isInstalled()
    }

    /// Installing the service also removes the old rule.
    func refresh() {
        isInstalled = rule.isInstalled()
    }

    func remove() async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        do {
            try await rule.remove()
            ResoLogger.privilege.info("Old sudoers rule removed")
        } catch AppError.privilegeRequired {
            // Prompt cancelled by the user
        } catch {
            errorMessage = error.localizedDescription
            ResoLogger.privilege.error(error.localizedDescription)
        }
        refresh()
        isWorking = false
    }
}
