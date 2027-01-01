import Combine
import Sparkle

// MARK: - UpdaterService
// Starts Sparkle: automatic checks, and on demand from the Reso menu.

@MainActor
final class UpdaterService: ObservableObject {

    /// False while a check is in progress.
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
