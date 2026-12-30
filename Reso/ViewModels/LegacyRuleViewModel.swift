import Foundation

// MARK: - LegacyRuleViewModel
// Signale la règle sudoers d'une version précédente jusqu'à sa suppression.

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

    /// L'installation du service supprime aussi l'ancienne règle.
    func refresh() {
        isInstalled = rule.isInstalled()
    }

    func remove() async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        do {
            try await rule.remove()
            ResoLogger.privilege.info("Ancienne règle sudoers supprimée")
        } catch AppError.privilegeRequired {
            // Invite annulée par l'utilisateur
        } catch {
            errorMessage = error.localizedDescription
            ResoLogger.privilege.error(error.localizedDescription)
        }
        refresh()
        isWorking = false
    }
}
