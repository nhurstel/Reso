import SwiftUI
import AppKit

@main
struct ResoApp: App {

    @StateObject private var viewModel = MainViewModel()
    @StateObject private var debugConsole = DebugConsoleService.shared
    @StateObject private var updater = UpdaterService()
    @AppStorage(AppSettings.appearanceModeKey) private var appearanceRaw: String = AppearanceMode.auto.rawValue

    /// @State (pas @AppStorage) pour éviter le hang XCTest :
    /// @AppStorage enregistre un observer KVO UserDefaults que SwiftUI
    /// évalue au moment de la création de la scène — ce qui bloque
    /// dans le contexte XCTest avant l'établissement de la connexion.
    @State private var menuBarEnabled: Bool

    init() {
        // Pendant les tests : pas de MenuBarExtra
        let enabled = !AppEnvironment.isRunningTests && AppSettings.isMenuBarEnabled()
        _menuBarEnabled = State(initialValue: enabled)
    }

    private var colorScheme: ColorScheme? {
        (AppearanceMode(rawValue: appearanceRaw) ?? .auto).colorScheme
    }

    private func applyAppearance() {
        switch AppearanceMode(rawValue: appearanceRaw) ?? .auto {
        case .auto:  NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:  NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    var body: some Scene {
        // Fenêtre principale
        Window("Reso", id: "main") {
            MainView()
                .environmentObject(viewModel)
                .environmentObject(viewModel.profileVM)
                .environmentObject(viewModel.legacyRuleVM)
                .environmentObject(viewModel.passwordVM)
                .environmentObject(viewModel.networkService)
                .environmentObject(viewModel.profileVM.profileStore)
                .environmentObject(viewModel.profileVM.historyStore)
                .environmentObject(viewModel.autoSwitchService)
                .environmentObject(viewModel.services.locationPermission)
                .environmentObject(viewModel.wolStore)
                .environmentObject(viewModel.monitoringService)
                .environmentObject(debugConsole)
                .preferredColorScheme(colorScheme)
                .onChange(of: appearanceRaw) { _ in
                    if !AppEnvironment.isRunningTests { applyAppearance() }
                }
                .onReceive(
                    NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
                        .receive(on: RunLoop.main)
                ) { _ in
                    // Sync le @State menuBarEnabled avec les changements
                    // écrits par SettingsView (@AppStorage) dans UserDefaults.
                    guard !AppEnvironment.isRunningTests else { return }
                    let enabled = AppSettings.isMenuBarEnabled()
                    if menuBarEnabled != enabled { menuBarEnabled = enabled }
                }
        }
        // Le fond de la fenêtre va jusqu'en haut, sans barre grise.
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1040, height: 680)
        .commands {
            ResoCommands(viewModel: viewModel, debugConsole: debugConsole, updater: updater)
        }

        // Fenêtre des réglages (⌘,)
        Settings {
            SettingsView()
                .environmentObject(viewModel)
                .environmentObject(viewModel.legacyRuleVM)
                .environmentObject(viewModel.passwordVM)
                .environmentObject(viewModel.profileVM)
                .environmentObject(viewModel.networkService)
                .environmentObject(viewModel.profileVM.profileStore)
                .environmentObject(viewModel.autoSwitchService)
                .environmentObject(viewModel.services.locationPermission)
                .environmentObject(debugConsole)
                .preferredColorScheme(colorScheme)
        }

        Window("À propos de Reso", id: AboutView.windowID) {
            AboutView().preferredColorScheme(colorScheme)
        }
        .windowResizability(.contentSize)
        // Ouverte par le menu Reso ; absente du menu Fenêtre.
        .commandsRemoved()

        // Barre des menus
        // @State (pas @AppStorage) évite le hang XCTest. Effet immédiat.
        MenuBarExtra(isInserted: $menuBarEnabled) {
            MenuBarView()
                .environmentObject(viewModel)
                .environmentObject(viewModel.profileVM)
                .environmentObject(viewModel.networkService)
                .environmentObject(viewModel.profileVM.profileStore)
                .environmentObject(viewModel.autoSwitchService)
                .environmentObject(viewModel.monitoringService)
                .preferredColorScheme(colorScheme)
        } label: {
            Image("MenuBarIcon").accessibilityLabel("Reso")
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Commands

struct ResoCommands: Commands {
    let viewModel: MainViewModel
    let debugConsole: DebugConsoleService
    @ObservedObject var updater: UpdaterService
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("À propos de Reso") { openWindow(id: AboutView.windowID) }
            Button("Rechercher une mise à jour…") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }

        // Menu Présentation : ⌘1 à ⌘7, dans l'ordre de la barre latérale
        CommandGroup(before: .sidebar) {
            ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { index, item in
                Button(item.title) { viewModel.selectedSidebarItem = item }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command])
            }
            Divider()
        }

        CommandGroup(after: .newItem) {
            Button("Créer un profil") {
                viewModel.profileVM.addProfile()
            }
            .keyboardShortcut("n", modifiers: [.command])

            Button("Créer un groupe…") {
                viewModel.selectedSidebarItem = .profiles
                viewModel.profileVM.createGroup(with: viewModel.profileVM.selectedProfiles)
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])

            Button("Enregistrer sous profil") {
                viewModel.profileVM.saveAsProfile(viewModel.selectedInterface)
                viewModel.selectedSidebarItem = .profiles
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])

            Divider()

            Button("Importer des profils…") {
                viewModel.profileVM.importProfiles()
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])

            Button("Exporter les profils…") {
                viewModel.profileVM.exportAllProfiles()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])

            Divider()

            Button("Actualiser les interfaces") {
                viewModel.networkService.refresh()
            }
            .keyboardShortcut("r", modifiers: [.command])

            Button("Vider le cache DNS") {
                viewModel.profileVM.flushDNS()
            }
        }

        // Menu Aide — remplace le groupe Help par défaut d'Apple
        CommandGroup(replacing: .help) {
            Button("Bug report") {
                viewModel.profileVM.exportReport(logs: debugConsole.entries)
            }
            .keyboardShortcut("b", modifiers: [.command, .shift])

            Divider()

            Button("Code source sur GitHub") {
                if let url = URL(string: "https://github.com/nhurstel/Reso") {
                    NSWorkspace.shared.open(url)
                }
            }

            Button("Signaler un bug sur GitHub") {
                if let url = URL(string: "https://github.com/nhurstel/Reso/issues/new") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}
