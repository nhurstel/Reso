import Foundation
import Combine
import SwiftUI

// MARK: - Sidebar navigation

enum SidebarItem: CaseIterable, Hashable {
    case interfaces
    case profiles
    case comparison
    case scanner
    case logs

    var title: String {
        switch self {
        case .interfaces:   return String(localized: "Interfaces")
        case .profiles:     return String(localized: "Profiles")
        case .comparison:   return "A/B"
        case .scanner:      return String(localized: "Local Network")
        case .logs:         return String(localized: "History")
        }
    }

    /// Content of the screen, shown as a tooltip.
    var summary: String {
        switch self {
        case .interfaces:   return String(localized: "Network interfaces of this Mac")
        case .profiles:     return String(localized: "Saved network profiles")
        case .comparison:   return String(localized: "Compare two profiles")
        case .scanner:      return String(localized: "Devices on the local network")
        case .logs:         return String(localized: "History of applied profiles")
        }
    }

    /// Configuration, local network, history.
    static let groups: [[SidebarItem]] = [
        [.interfaces, .profiles, .comparison],
        [.scanner],
        [.logs]
    ]
}

// MARK: - MainViewModel
// Lightweight coordinator: navigation and selection.
// The services are owned by ServiceContainer (injected).

@MainActor
final class MainViewModel: ObservableObject {

    // MARK: - Navigation

    @Published var selectedSidebarItem: SidebarItem = .interfaces
    @Published private var selectedInterfaceName: String?
    /// Always read from NetworkService: a copy would keep the old address.
    var selectedInterface: NetworkInterface? {
        get { selectedInterfaceName.flatMap { services.networkService.interface(named: $0) } }
        set { selectedInterfaceName = newValue?.bsdName }
    }

    // MARK: - Sub-ViewModels

    let profileVM: ProfileViewModel
    let legacyRuleVM: LegacyRuleViewModel
    let passwordVM: PasswordViewModel

    // MARK: - Services (delegated to the container)

    let services: ServiceContainer

    /// Shortcuts for compatibility with the existing views
    var networkService: NetworkService { services.networkService }
    var autoSwitchService: AutoSwitchService { services.autoSwitchService }
    var wolStore: WoLStore { services.wolStore }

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
