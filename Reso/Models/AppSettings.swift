import SwiftUI

// MARK: - AppSettings
// Clés et valeurs par défaut pour les préférences utilisateur.
// Utilisé avec @AppStorage dans les vues et UserDefaults.standard dans les services.

enum AppSettings {

    // MARK: - Keys

    static let launchAtLoginKey      = "com.reso.launchAtLogin"
    static let autoSwitchCooldownKey = "com.reso.autoswitch.cooldown"
    static let historyMaxEntriesKey  = "com.reso.history.maxEntries"
    static let appearanceModeKey     = "com.reso.appearance"
    static let hasSeenOnboardingKey  = "com.reso.hasSeenOnboarding"
    static let debugConsoleEnabledKey = "com.reso.debug.console"
    static let menuBarEnabledKey     = "com.reso.menubar.enabled"
    static let quickAccessVersionKey = "com.reso.quickAccess.version"
    static let quickAccessProxyKey   = "com.reso.quickAccess.includesProxy"
    static let quickAccessBannerDismissedKey = "com.reso.quickAccess.bannerDismissed"
    static let collapsedGroupsKey    = "com.reso.profiles.collapsedGroups"

    // MARK: - Defaults

    static let defaultCooldown: Int   = 5       // secondes
    static let defaultMaxEntries: Int = 20
    static let historyRange = 5...200

    // MARK: - Lecture

    /// Affichée par défaut. `bool(forKey:)` renverrait `false` tant que la clé n'existe pas.
    static func isMenuBarEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: menuBarEnabledKey) as? Bool ?? true
    }
}

// MARK: - AppearanceMode

enum AppearanceMode: String, CaseIterable, Identifiable {
    case auto  = "auto"
    case light = "light"
    case dark  = "dark"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto:  return "Automatique"
        case .light: return "Clair"
        case .dark:  return "Sombre"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .auto:  return nil
        case .light: return .light
        case .dark:  return .dark
        }
    }
}
