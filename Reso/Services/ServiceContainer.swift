import AppKit
import Combine

// MARK: - ServiceContainer
// Dependency container: creates and owns all the services.
// MainViewModel delegates the ownership of the services here, which makes
// them easy to inject in tests.

@MainActor
final class ServiceContainer: ObservableObject {

    // MARK: - Core services

    let networkService: NetworkService
    let profileStore: ProfileStore
    let historyStore: HistoryStore
    let networkApplier: NetworkApplier
    let autoSwitchService: AutoSwitchService
    let wolStore: WoLStore
    let monitoringService: MonitoringService

    let locationPermission = LocationPermissionService()

    // MARK: - Private

    /// Nil during tests: the real widget must not show their data.
    private var widgetPublisher: WidgetPublisher?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Init

    /// - Parameter storage: production folder, or a temporary one during tests
    ///   (the host app of the tests must never open the real profiles).
    init(
        storage: StorageLocation = AppEnvironment.isRunningTests ? .ephemeral() : .production,
        networkService: NetworkService? = nil,
        profileStore: ProfileStore? = nil,
        historyStore: HistoryStore? = nil,
        networkApplier: NetworkApplier? = nil,
        wolStore: WoLStore? = nil,
        monitoringService: MonitoringService? = nil
    ) {
        let ns = networkService ?? NetworkService()
        let ps = profileStore ?? ProfileStore(storage: storage)
        let hs = historyStore ?? HistoryStore(storage: storage)
        let na = networkApplier ?? (AppEnvironment.isRunningTests ? .preview() : .live())

        self.networkService = ns
        self.profileStore = ps
        self.historyStore = hs
        self.networkApplier = na
        self.wolStore = wolStore ?? WoLStore(storage: storage)
        let ms = monitoringService ?? MonitoringService()
        self.monitoringService = ms
        self.autoSwitchService = AutoSwitchService(networkService: ns, profileStore: ps)

        if !AppEnvironment.isRunningTests {
            widgetPublisher = WidgetPublisher(networkService: ns, profileStore: ps, monitoringService: ms)
        }
        locationPermission.onAuthorized = { [weak ns] in ns?.refresh() }

        // Writes are asynchronous: wait for the last one before quitting.
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.profileStore.flush()
                    self?.historyStore.flush()
                    self?.wolStore.flush()
                }
            }
            .store(in: &cancellables)

        // Deferred setup to avoid "Publishing changes from within view updates"
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.autoSwitchService.configure(applier: na, historyStore: hs)
        }
    }
}
