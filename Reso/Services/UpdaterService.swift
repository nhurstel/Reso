import Combine
import Network
import Sparkle

// MARK: - UpdaterService
// Starts Sparkle: check at each launch, then once a day, and on demand from the Reso menu.

@MainActor
final class UpdaterService: ObservableObject {

    /// False while a check is in progress, and until the Mac has a connection.
    @Published private(set) var canCheckForUpdates = false

    private let controller = SPUStandardUpdaterController(
        startingUpdater: false,
        updaterDelegate: nil,
        userDriverDelegate: nil)
    private let connection = NWPathMonitor()

    init() {
        controller.updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
        guard !AppEnvironment.isRunningTests else { return }

        // Opened with the session, Reso can be ready before the Wi-Fi: a check would fail without a message.
        connection.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in self?.start() }
        }
        connection.start(queue: .main)
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    /// Runs once, at the first connection. Sparkle only shows a window if it finds a new version.
    private func start() {
        guard connection.pathUpdateHandler != nil else { return }
        connection.pathUpdateHandler = nil
        connection.cancel()

        controller.startUpdater()
        if controller.updater.automaticallyChecksForUpdates {
            controller.updater.checkForUpdatesInBackground()
        }
    }
}
