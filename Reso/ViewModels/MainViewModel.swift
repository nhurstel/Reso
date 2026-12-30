import Foundation
import Combine
import SwiftUI

// MARK: - Sidebar navigation

enum SidebarItem: CaseIterable, Hashable {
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
        case .comparison:   return "A/B"
        case .diagnostics:  return "Diagnostic"
        case .scanner:      return "Réseau local"
        case .monitoring:   return "Supervision"
        case .logs:         return "Historique"
        }
    }

    /// Contenu de l'écran, affiché en infobulle.
    var summary: String {
        switch self {
        case .interfaces:   return "Interfaces réseau du Mac"
        case .profiles:     return "Profils réseau enregistrés"
        case .comparison:   return "Comparer deux profils"
        case .diagnostics:  return "Ping, traceroute, résolution DNS, adresse IP publique et débit"
        case .scanner:      return "Équipements présents sur le réseau local"
        case .monitoring:   return "Débit, latence et perte de paquets en temps réel"
        case .logs:         return "Historique des profils appliqués"
        }
    }

    /// Configuration, outils, historique.
    static let groups: [[SidebarItem]] = [
        [.interfaces, .profiles, .comparison],
        [.diagnostics, .scanner, .monitoring],
        [.logs]
    ]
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
    let legacyRuleVM: LegacyRuleViewModel
    let passwordVM: PasswordViewModel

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

        self.legacyRuleVM = LegacyRuleViewModel(rule: AppEnvironment.isRunningTests ? .absent : .live)
        self.passwordVM = PasswordViewModel(
            service: AppEnvironment.isRunningTests ? .fixed(.notInstalled) : .live)
    }
}
