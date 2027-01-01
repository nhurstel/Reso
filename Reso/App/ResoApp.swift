import SwiftUI
import AppKit

@main
struct ResoApp: App {

    @StateObject private var viewModel = MainViewModel()
    @StateObject private var debugConsole = DebugConsoleService.shared
    @StateObject private var updater = UpdaterService()
    @AppStorage(AppSettings.appearanceModeKey) private var appearanceRaw: String = AppearanceMode.auto.rawValue

    /// @State (not @AppStorage) to avoid an XCTest hang:
    /// @AppStorage registers a UserDefaults KVO observer that SwiftUI
    /// evaluates when the scene is created, which blocks
    /// in the XCTest context before the connection is established.
    @State private var menuBarEnabled: Bool

    init() {
        // During tests: no MenuBarExtra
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
        // Main window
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
                    // Keep the menuBarEnabled @State in sync with the changes
                    // SettingsView writes (@AppStorage) to UserDefaults.
                    guard !AppEnvironment.isRunningTests else { return }
                    let enabled = AppSettings.isMenuBarEnabled()
                    if menuBarEnabled != enabled { menuBarEnabled = enabled }
                }
        }
        // The window background goes all the way up, without a gray bar.
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1040, height: 680)
        .commands {
            ResoCommands(viewModel: viewModel, debugConsole: debugConsole, updater: updater)
        }

        // Settings window (⌘,)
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

        Window("About Reso", id: AboutView.windowID) {
            AboutView().preferredColorScheme(colorScheme)
        }
        .windowResizability(.contentSize)
        // Opened from the Reso menu; absent from the Window menu.
        .commandsRemoved()

        // Menu bar
        // @State (not @AppStorage) avoids the XCTest hang. Immediate effect.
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
            Button("About Reso") { openWindow(id: AboutView.windowID) }
            Button("Check for Updates…") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }

        // View menu: ⌘1 to ⌘7, in sidebar order
        CommandGroup(before: .sidebar) {
            ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { index, item in
                Button(item.title) { viewModel.selectedSidebarItem = item }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command])
            }
            Divider()
        }

        CommandGroup(after: .newItem) {
            Button("New Profile") {
                viewModel.profileVM.addProfile()
            }
            .keyboardShortcut("n", modifiers: [.command])

            Button("New Group…") {
                viewModel.selectedSidebarItem = .profiles
                viewModel.profileVM.createGroup(with: viewModel.profileVM.selectedProfiles)
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])

            Button("Save as Profile") {
                viewModel.profileVM.saveAsProfile(viewModel.selectedInterface)
                viewModel.selectedSidebarItem = .profiles
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])

            Divider()

            Button("Import Profiles…") {
                viewModel.profileVM.importProfiles()
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])

            Button("Export Profiles…") {
                viewModel.profileVM.exportAllProfiles()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])

            Divider()

            Button("Refresh Interfaces") {
                viewModel.networkService.refresh()
            }
            .keyboardShortcut("r", modifiers: [.command])

            Button("Flush DNS Cache") {
                viewModel.profileVM.flushDNS()
            }
        }

        // Help menu: replaces Apple's default Help group
        CommandGroup(replacing: .help) {
            Button("Bug Report") {
                viewModel.profileVM.exportReport(logs: debugConsole.entries)
            }
            .keyboardShortcut("b", modifiers: [.command, .shift])

            Divider()

            Button("Source Code on GitHub") {
                if let url = URL(string: "https://github.com/nhurstel/Reso") {
                    NSWorkspace.shared.open(url)
                }
            }

            Button("Report a Bug on GitHub") {
                if let url = URL(string: "https://github.com/nhurstel/Reso/issues/new") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}
