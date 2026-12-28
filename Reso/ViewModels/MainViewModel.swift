import Foundation
import Combine
import SwiftUI

// MARK: - Sidebar navigation

enum SidebarItem: Hashable {
    case interfaces
    case profiles
    case comparison
    case diagnostics
    case scanner
    case monitoring
    case logs

    var title: String {
        switch self {
        case .interfaces:   return "Interfaces"
        case .profiles:     return "Profils"
        case .comparison:   return "Comparaison"
        case .diagnostics:  return "Diagnostic"
        case .scanner:      return "Réseau local"
        case .monitoring:   return "Supervision"
        case .logs:         return "Historique"
        }
    }

    var icon: String {
        switch self {
        case .interfaces:   return "network"
        case .profiles:     return "rectangle.stack"
        case .comparison:   return "square.split.2x1"
        case .diagnostics:  return "stethoscope"
        case .scanner:      return "antenna.radiowaves.left.and.right"
        case .monitoring:   return "chart.xyaxis.line"
        case .logs:         return "clock.arrow.circlepath"
        }
    }
}

// MARK: - MainViewModel
// Coordinateur léger : navigation et sélection.
// Les services sont possédés par ServiceContainer (injecté).

@MainActor
final class MainViewModel: ObservableObject {

    // MARK: - Navigation

    @Published var selectedSidebarItem: SidebarItem = .interfaces
    @Published private var selectedInterfaceName: String?
    /// Toujours relue dans NetworkService : une copie garderait l'ancienne adresse.
    var selectedInterface: NetworkInterface? {
        get { selectedInterfaceName.flatMap { services.networkService.interface(named: $0) } }
        set { selectedInterfaceName = newValue?.bsdName }
    }

    // MARK: - Sub-ViewModels

    let profileVM: ProfileViewModel
    let privilegeVM: PrivilegeViewModel

    // MARK: - Services (délégués au container)

    let services: ServiceContainer

    /// Raccourcis pour compatibilité avec les vues existantes
    var networkService: NetworkService { services.networkService }
    var autoSwitchService: AutoSwitchService { services.autoSwitchService }
    var wolStore: WoLStore { services.wolStore }
    var monitoringService: MonitoringService { services.monitoringService }

    // MARK: - Init

    @MainActor
    init(services: ServiceContainer? = nil) {
        let sc = services ?? ServiceContainer()
        self.services = sc

        self.profileVM = ProfileViewModel(
            profileStore: sc.profileStore,
            historyStore: sc.historyStore,
            applier: sc.networkApplier,
            networkService: sc.networkService
        )

        self.privilegeVM = PrivilegeViewModel(
            quickAccess: AppEnvironment.isRunningTests ? .fixed(.notInstalled) : .live)
    }
}
