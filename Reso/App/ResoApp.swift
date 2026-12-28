import SwiftUI
import AppKit

@main
struct ResoApp: App {

    @StateObject private var viewModel = MainViewModel()
    @StateObject private var debugConsole = DebugConsoleService.shared
    @StateObject private var updater = UpdaterService()
    @AppStorage(AppSettings.appearanceModeKey) private var appearanceRaw: String = AppearanceMode.auto.rawValue
    @State private var showSplash = !AppEnvironment.isRunningTests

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
                .environmentObject(viewModel.privilegeVM)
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
                .overlay {
                    if showSplash {
                        SplashScreen { showSplash = false }
                            .transition(.opacity)
                    }
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 960, height: 640)
        .commands {
            ResoCommands(viewModel: viewModel, debugConsole: debugConsole, updater: updater)
        }

        // Préférences (⌘,)
        Settings {
            SettingsView()
                .environmentObject(viewModel)
                .environmentObject(viewModel.profileVM)
                .environmentObject(viewModel.privilegeVM)
                .environmentObject(viewModel.networkService)
                .environmentObject(viewModel.profileVM.profileStore)
                .environmentObject(viewModel.autoSwitchService)
                .environmentObject(viewModel.services.locationPermission)
                .environmentObject(debugConsole)
                .preferredColorScheme(colorScheme)
        }

        // Menu bar — logo Reso (trois cercles identité visuelle)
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
            Image(nsImage: Self.makeMenuBarIcon())
        }
        .menuBarExtraStyle(.window)
    }

    // MARK: - Menu bar icon (trois cercles — identité visuelle Reso)

    /// Génère un NSImage 18×18 avec les trois cercles Reso.
    /// Rendu programmatique car le menu bar macOS n'accepte que des Image.
    private static func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: true) { rect in
            let s = rect.width / 512.0

            // Cercle haut gauche — corail #FF9A76
            NSColor(red: 1.0, green: 0.604, blue: 0.463, alpha: 0.85).setFill()
            NSBezierPath(ovalIn: NSRect(
                x: (202 - 118) * s, y: (202 - 118) * s,
                width: 236 * s, height: 236 * s
            )).fill()

            // Cercle haut droit — pêche #FFDBC1
            NSColor(red: 1.0, green: 0.859, blue: 0.757, alpha: 0.9).setFill()
            NSBezierPath(ovalIn: NSRect(
                x: (320 - 118) * s, y: (202 - 118) * s,
                width: 236 * s, height: 236 * s
            )).fill()

            // Cercle bas — rouge doux #F76E6E
            NSColor(red: 0.969, green: 0.431, blue: 0.431, alpha: 0.7).setFill()
            NSBezierPath(ovalIn: NSRect(
                x: (261 - 118) * s, y: (310 - 118) * s,
                width: 236 * s, height: 236 * s
            )).fill()

            return true
        }
        img.isTemplate = false
        return img
    }
}

// MARK: - Commands

struct ResoCommands: Commands {
    let viewModel: MainViewModel
    let debugConsole: DebugConsoleService
    @ObservedObject var updater: UpdaterService

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Rechercher les mises à jour…") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }

        CommandGroup(after: .newItem) {
            Button("Nouveau profil") {
                viewModel.profileVM.addProfile()
            }
            .keyboardShortcut("n", modifiers: [.command])

            Button("Capturer la configuration active") {
                viewModel.profileVM.snapshotCurrentInterface(viewModel.selectedInterface)
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])

            Divider()

            Button("Importer des profils…") {
                viewModel.profileVM.importProfiles()
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])

            Button("Exporter tous les profils…") {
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
            Button("Exporter un rapport d’anomalie…") {
                Task { @MainActor in
                    BugReporter.export(logs: debugConsole.entries)
                }
            }
            .keyboardShortcut("b", modifiers: [.command, .shift])

            Divider()

            Button("Code source sur GitHub") {
                if let url = URL(string: "https://github.com/nhurstel/Reso") {
                    NSWorkspace.shared.open(url)
                }
            }

            Button("Signaler une anomalie sur GitHub") {
                if let url = URL(string: "https://github.com/nhurstel/Reso/issues/new") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}
