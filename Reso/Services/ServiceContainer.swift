import AppKit
import Combine

// MARK: - ServiceContainer
// Conteneur de dépendances : crée et possède tous les services.
// MainViewModel délègue la propriété des services ici, ce qui permet
// de les injecter facilement dans les tests.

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

    /// Nil pendant les tests : le widget réel ne doit pas afficher leurs données.
    private var widgetPublisher: WidgetPublisher?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Init

    /// - Parameter storage: dossier de production, ou temporaire pendant les tests
    ///   (l'app hôte des tests ne doit jamais ouvrir les vrais profils).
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

        // Les écritures sont asynchrones : attendre la dernière avant de quitter.
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.profileStore.flush()
                    self?.historyStore.flush()
                    self?.wolStore.flush()
                }
            }
            .store(in: &cancellables)

        // Configuration différée pour éviter "Publishing changes from within view updates"
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.autoSwitchService.configure(applier: na, historyStore: hs)
        }
    }
}
