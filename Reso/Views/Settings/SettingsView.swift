import SwiftUI
@preconcurrency import ServiceManagement

// MARK: - SettingsView
// Settings window (⌘,): General, Wi-Fi Switching, Password.

struct SettingsView: View {
    enum Tab: CaseIterable {
        case general, autoSwitch, password

        var title: String {
            switch self {
            case .general:    return String(localized: "General")
            case .autoSwitch: return String(localized: "Wi-Fi switching")
            case .password:   return String(localized: "Password")
            }
        }
    }

    @State private var tab = Tab.general

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TabLinks(label: String(localized: "Settings"), options: Tab.allCases, selection: $tab, title: \.title)
                .padding(.horizontal, DashboardTheme.margin)
                .padding(.vertical, 12)
            Rule()
            switch tab {
            case .general:    GeneralSettingsTab()
            case .autoSwitch: AutoSwitchSettingsTab()
            case .password:   PasswordSettingsTab()
            }
        }
        .frame(width: 540, height: 680)
        .appSurface()
    }
}

// MARK: - Layout

private struct SettingsPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) { content }
                .padding(DashboardTheme.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .appSurface()
    }
}

/// Name of the setting, then its consequence if the name is not enough.
private struct SettingToggle: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                if let detail { Caption(detail) }
            }
        }
        .toggleStyle(.square)
    }
}

private struct Caption: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .caption()
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - General tab

struct GeneralSettingsTab: View {

    @EnvironmentObject var debugConsole: DebugConsoleService
    @AppStorage(AppSettings.debugConsoleEnabledKey) private var debugConsoleEnabled = false
    @AppStorage(AppSettings.menuBarEnabledKey) private var menuBarEnabled: Bool = true
    @AppStorage(AppSettings.appearanceModeKey) private var appearanceRaw: String = AppearanceMode.auto.rawValue
    @AppStorage(AppSettings.historyMaxEntriesKey) private var historyMaxEntries: Int = AppSettings.defaultMaxEntries
    @State private var language = AppLanguage.saved(in: .standard, domain: Bundle.main.bundleIdentifier ?? "")
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?
    @State private var reportMessage: String?
    @State private var reportError: String?

    private var selectedLanguage: Binding<AppLanguage> {
        Binding(
            get: { language },
            set: {
                _ = AppLanguage.atLaunch
                language = $0
                $0.save(in: .standard)
            }
        )
    }

    private var selectedAppearance: Binding<AppearanceMode> {
        Binding(
            get: { AppearanceMode(rawValue: appearanceRaw) ?? .auto },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    var body: some View {
        SettingsPage {
            FormSection(String(localized: "Startup")) {
                VStack(alignment: .leading, spacing: 4) {
                    SettingToggle(
                        title: String(localized: "Open Reso at login"),
                        isOn: Binding(get: { launchesAtLogin }, set: { setLaunchAtLogin($0) }))
                    if let launchError { ErrorText(launchError) }
                }
                SettingToggle(
                    title: String(localized: "Show Reso in the menu bar"),
                    detail: String(localized: "IP addresses and profiles available without opening the window."),
                    isOn: $menuBarEnabled)
            }

            FormSection(String(localized: "Language")) {
                RadioGroup(
                    label: String(localized: "Language"), options: AppLanguage.allCases,
                    selection: selectedLanguage, title: \.label)
                Caption(String(localized: "Automatic: same as the macOS setting."))
                if language != AppLanguage.atLaunch {
                    Text("The language changes when Reso restarts.")
                    Button("Restart Reso", action: AppRelauncher.relaunch).buttonStyle(.framed)
                }
            }

            FormSection(String(localized: "Appearance")) {
                RadioGroup(
                    label: String(localized: "Appearance"), options: AppearanceMode.allCases,
                    selection: selectedAppearance, title: \.label)
                Caption(String(localized: "Automatic: same as the macOS setting."))
            }

            FormSection(String(localized: "History")) {
                VStack(alignment: .leading, spacing: 6) {
                    NumberInput(
                        label: String(localized: "Maximum number of entries"), value: $historyMaxEntries,
                        range: AppSettings.historyRange, step: 5)
                    Caption(String(localized: "From 5 to 200. The oldest entries are deleted."))
                }
            }

            FormSection(String(localized: "Troubleshooting")) {
                SettingToggle(
                    title: String(localized: "Show console"),
                    detail: String(localized: "Commands that were run, at the bottom of the window."),
                    isOn: $debugConsoleEnabled)
                VStack(alignment: .leading, spacing: 6) {
                    Button("Bug Report", action: exportReport).buttonStyle(.framed)
                    if let reportError { ErrorText(reportError) }
                    if let reportMessage { StatusLabel(.normal, reportMessage) }
                    Caption(String(localized: "Saves a .log file: version, system and latest messages."))
                }
            }
        }
    }

    private func setLaunchAtLogin(_ isEnabled: Bool) {
        launchError = nil
        do {
            if isEnabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchesAtLogin = isEnabled
            ResoLogger.ui.info("Launch at login: \(isEnabled ? "on" : "off")")
        } catch {
            ResoLogger.ui.error("Launch at login failed: \(error.localizedDescription)")
            launchError = String(localized: "Change refused by macOS. Check System Settings, General, Login Items.")
        }
    }

    private func exportReport() {
        (reportMessage, reportError) = (nil, nil)
        do {
            if try BugReporter.export(logs: debugConsole.entries) {
                reportMessage = String(localized: "Bug report exported at \(Measure.time(Date()))")
            }
        } catch {
            reportError = String(localized: "Export failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - Wi-Fi Switching tab

struct AutoSwitchSettingsTab: View {
    @EnvironmentObject var autoSwitchService: AutoSwitchService
    @EnvironmentObject var profileStore: ProfileStore

    private var autoSwitchProfiles: [NetworkProfile] {
        profileStore.profiles.filter { $0.isAutoSwitchEnabled }
    }

    var body: some View {
        SettingsPage {
            FormSection(String(localized: "Wi-Fi switching")) {
                SettingToggle(
                    title: String(localized: "Switch profile based on Wi-Fi"),
                    detail: String(localized: "Example: the Mac joins the office Wi-Fi, Reso applies the Office profile."),
                    isOn: $autoSwitchService.isEnabled)
                if autoSwitchService.isEnabled {
                    SettingToggle(
                        title: String(localized: "Show a notification at each switch"),
                        isOn: $autoSwitchService.notificationsEnabled)
                }
                if let name = autoSwitchService.lastAutoSwitchedProfileName,
                   let date = autoSwitchService.lastAutoSwitchDate {
                    Text("Last switch: \(name), \(Measure.dayAndTime(date))")
                }
                LocationPermissionNotice()
            }

            FormSection(String(localized: "Associated Wi-Fi networks")) {
                if autoSwitchProfiles.isEmpty {
                    Text("No Wi-Fi network associated with a profile")
                    Caption(String(localized: "Edit a profile, then fill in the “Wi-Fi switching” section."))
                } else {
                    VStack(spacing: 0) { ForEach(autoSwitchProfiles, content: row) }
                        .padding(.top, -12)
                }
            }
        }
    }

    private func row(_ profile: NetworkProfile) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(profile.autoSwitchSSIDs.joined(separator: ", "))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("→").accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                ProfileIcon(icon: profile.icon, color: profile.profileColor)
                Text(profile.name)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .lineLimit(1)
        .padding(.vertical, DashboardTheme.rowSpacing)
        .overlay(alignment: .bottom) { Rule() }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Password tab

struct PasswordSettingsTab: View {
    @EnvironmentObject var passwordVM: PasswordViewModel
    @EnvironmentObject var legacyRuleVM: LegacyRuleViewModel

    private var explanation: String {
        switch passwordVM.status {
        case .active:
            return String(localized: "Reso changes network settings and flushes the DNS cache without asking for anything.")
        case .outdated:
            return String(localized: "The authorization applies to another version of Reso, or to another account. In the meantime, macOS may ask for the password.")
        case .blocked:
            return String(localized: "Allow it in System Settings, General, Login Items & Extensions. In the meantime, macOS may ask for the password.")
        case .notInstalled, .unsupported:
            return passwordVM.isPasswordRequired
                ? String(localized: "macOS protects this Mac’s network settings. Applying a profile therefore requires an administrator password.")
                : String(localized: "On this account, macOS lets network settings be changed freely. Only flushing the DNS cache requires the password.")
        }
    }

    private static let facts = [
        (String(localized: "Allows"), String(localized: "Changing addresses, DNS servers and proxies, flushing the DNS cache. Nothing else.")),
        (String(localized: "Who"), String(localized: "This version of Reso, on this account. Other apps have no access to it.")),
        (String(localized: "Until"), String(localized: "The next version of Reso: macOS will then ask for the password once.")),
        (String(localized: "Risk"), String(localized: "Malware already running on this account could change Reso’s profiles.")),
    ]

    var body: some View {
        SettingsPage {
            FormSection(String(localized: "Administrator password")) {
                status
                Text(explanation).fixedSize(horizontal: false, vertical: true)
            }
            if passwordVM.status == .unsupported {
                Caption(String(localized: "The permanent authorization requires macOS 14, an Apple chip and a published version of Reso."))
            } else {
                DataSection(String(localized: "The permanent authorization")) {
                    ForEach(Self.facts, id: \.0) { title, text in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(title).bold().frame(width: 60, alignment: .leading)
                            Text(text)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 5)
                        .accessibilityElement(children: .combine)
                    }
                }
                controls
            }
        }
        .task { await passwordVM.refresh() }
    }

    /// Entering the password is a choice, not a fault: text without a symbol.
    @ViewBuilder
    private var status: some View {
        switch passwordVM.status {
        case .active:   StatusLabel(.normal, String(localized: "Password not requested")).bold()
        case .outdated: StatusLabel(.alert, String(localized: "Authorization to renew")).bold()
        case .blocked:  StatusLabel(.alert, String(localized: "Authorization blocked by macOS")).bold()
        case .notInstalled, .unsupported:
            Text(passwordVM.isPasswordRequired
                ? "Password requested at each change"
                : "Password requested for the DNS cache").bold()
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if passwordVM.status != .active {
                    ActionButton(
                        passwordVM.status == .notInstalled ? String(localized: "Stop Asking for the Password") : String(localized: "Renew Authorization"),
                        isBusy: passwordVM.isWorking
                    ) {
                        Task {
                            await passwordVM.install()
                            legacyRuleVM.refresh()
                        }
                    }
                    .buttonStyle(.prominent)
                }
                if passwordVM.status.isInstalled {
                    Button("Remove Authorization") { Task { await passwordVM.uninstall() } }
                        .buttonStyle(.framed)
                        .disabled(passwordVM.isWorking)
                }
            }
            Caption(String(localized: "macOS asks for the password to confirm."))
            if let message = passwordVM.errorMessage { ErrorText(message) }
        }
    }
}
