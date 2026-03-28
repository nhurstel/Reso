import Combine
import Foundation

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

    // MARK: - Combine

    private var cancellables = Set<AnyCancellable>()

    // MARK: - Init

    init(
        networkService: NetworkService? = nil,
        profileStore: ProfileStore? = nil,
        historyStore: HistoryStore? = nil,
        networkApplier: NetworkApplier? = nil,
        wolStore: WoLStore? = nil,
        monitoringService: MonitoringService? = nil
    ) {
        let ns = networkService ?? NetworkService()
        let ps = profileStore ?? ProfileStore()
        let hs = historyStore ?? HistoryStore()
        let na = networkApplier ?? NetworkApplier()

        self.networkService = ns
        self.profileStore = ps
        self.historyStore = hs
        self.networkApplier = na
        self.wolStore = wolStore ?? WoLStore()
        self.monitoringService = monitoringService ?? MonitoringService()
        self.autoSwitchService = AutoSwitchService(networkService: ns, profileStore: ps)

        // Invalide le cache des noms de service réseau à chaque refresh d'interfaces
        ns.$interfaces
            .dropFirst()
            .sink { [weak na] _ in na?.invalidateServiceNameCache() }
            .store(in: &self.cancellables)

        // Configuration différée pour éviter "Publishing changes from within view updates"
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.autoSwitchService.configure(applier: na, historyStore: hs)
        }
    }
}
