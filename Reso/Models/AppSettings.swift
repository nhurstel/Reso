import SwiftUI

// MARK: - AppSettings
// Keys and default values of the user preferences.
// Used with @AppStorage in views and UserDefaults.standard in services.

enum AppSettings {

    // MARK: - Keys

    static let launchAtLoginKey      = "com.reso.launchAtLogin"
    static let autoSwitchCooldownKey = "com.reso.autoswitch.cooldown"
    static let historyMaxEntriesKey  = "com.reso.history.maxEntries"
    static let appearanceModeKey     = "com.reso.appearance"
    static let hasSeenOnboardingKey  = "com.reso.hasSeenOnboarding"
    static let debugConsoleEnabledKey = "com.reso.debug.console"
    static let menuBarEnabledKey     = "com.reso.menubar.enabled"
    static let collapsedGroupsKey    = "com.reso.profiles.collapsedGroups"

    // MARK: - Defaults

    static let defaultCooldown: Int   = 5       // seconds
    static let defaultMaxEntries: Int = 20
    static let historyRange = 5...200

    // MARK: - Reading

    /// Shown by default. `bool(forKey:)` would return `false` as long as the key does not exist.
    static func isMenuBarEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: menuBarEnabledKey) as? Bool ?? true
    }
}

// MARK: - AppLanguage
// Stored under the key macOS itself uses for System Settings, General, Language & Region, Applications:
// both settings stay in sync, and the menus and Sparkle follow. Read by macOS when the app launches.

enum AppLanguage: String, CaseIterable, Identifiable {
    case automatic = ""
    case english = "en"
    case french  = "fr"

    static let key = "AppleLanguages"

    var id: String { rawValue }

    /// Each language is listed under its own name.
    var label: String {
        switch self {
        case .automatic: return String(localized: "Automatic")
        case .english:   return "English"
        case .french:    return "Français"
        }
    }

    /// Setting in effect, read once: a change only applies at the next launch.
    static let atLaunch = saved(in: .standard, domain: Bundle.main.bundleIdentifier ?? "")

    /// - Parameter domain: preferences of the app alone. `object(forKey:)` would return the languages of macOS.
    static func saved(in defaults: UserDefaults, domain: String) -> AppLanguage {
        let languages = defaults.persistentDomain(forName: domain)?[key] as? [String]
        let code = languages?.first.flatMap { Locale.Language(identifier: $0).languageCode?.identifier }
        return code.flatMap(AppLanguage.init) ?? .automatic
    }

    func save(in defaults: UserDefaults) {
        if self == .automatic { defaults.removeObject(forKey: Self.key) }
        else { defaults.set([rawValue], forKey: Self.key) }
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
        case .auto:  return String(localized: "Automatic")
        case .light: return String(localized: "Light")
        case .dark:  return String(localized: "Dark")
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
