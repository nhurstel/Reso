import Combine
import Sparkle

// MARK: - UpdaterService
// Démarre Sparkle : vérification automatique, et à la demande depuis le menu Reso.

@MainActor
final class UpdaterService: ObservableObject {

    /// Faux pendant une vérification en cours.
    @Published private(set) var canCheckForUpdates = false

    private let controller: SPUStandardUpdaterController

    init() {
        controller = SPUStandardUpdaterController(
            startingUpdater: !AppEnvironment.isRunningTests,
            updaterDelegate: nil,
            userDriverDelegate: nil)
        controller.updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}
