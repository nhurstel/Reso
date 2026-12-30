import SwiftUI
@preconcurrency import ServiceManagement

// MARK: - SettingsView
// Fenêtre de réglages (⌘,) : Général, Profil par Wi-Fi, Mot de passe.

struct SettingsView: View {
    enum Tab: CaseIterable {
        case general, autoSwitch, password

        var title: String {
            switch self {
            case .general:    return "Général"
            case .autoSwitch: return "Profil par Wi-Fi"
            case .password:   return "Mot de passe"
            }
        }
    }

    @State private var tab = Tab.general

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TabLinks(label: "Réglages", options: Tab.allCases, selection: $tab, title: \.title)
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

// MARK: - Mise en page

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

/// Nom du réglage, puis sa conséquence si le nom ne suffit pas.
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

// MARK: - Onglet Général

struct GeneralSettingsTab: View {

    @EnvironmentObject var debugConsole: DebugConsoleService
    @AppStorage(AppSettings.debugConsoleEnabledKey) private var debugConsoleEnabled = false
    @AppStorage(AppSettings.menuBarEnabledKey) private var menuBarEnabled: Bool = true
    @AppStorage(AppSettings.appearanceModeKey) private var appearanceRaw: String = AppearanceMode.auto.rawValue
    @AppStorage(AppSettings.historyMaxEntriesKey) private var historyMaxEntries: Int = AppSettings.defaultMaxEntries
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?
    @State private var reportMessage: String?
    @State private var reportError: String?

    private var selectedAppearance: Binding<AppearanceMode> {
        Binding(
            get: { AppearanceMode(rawValue: appearanceRaw) ?? .auto },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    var body: some View {
        SettingsPage {
            FormSection("Démarrage") {
                VStack(alignment: .leading, spacing: 4) {
                    SettingToggle(
                        title: "Lancer Reso à l’ouverture de session",
                        isOn: Binding(get: { launchesAtLogin }, set: setLaunchAtLogin))
                    if let launchError { ErrorText(launchError) }
                }
                SettingToggle(
                    title: "Afficher Reso dans la barre des menus",
                    detail: "Adresses IP et profils accessibles sans ouvrir la fenêtre.",
                    isOn: $menuBarEnabled)
            }

            FormSection("Thème") {
                RadioGroup(
                    label: "Thème", options: AppearanceMode.allCases,
                    selection: selectedAppearance, title: \.label)
                Caption("Automatique : comme le réglage de macOS.")
            }

            FormSection("Historique") {
                VStack(alignment: .leading, spacing: 6) {
                    NumberInput(
                        label: "Nombre maximal d’entrées", value: $historyMaxEntries,
                        range: AppSettings.historyRange, step: 5)
                    Caption("De 5 à 200. Les plus anciennes sont supprimées.")
                }
            }

            FormSection("Dépannage") {
                SettingToggle(
                    title: "Afficher la console",
                    detail: "Commandes exécutées, en bas de la fenêtre.",
                    isOn: $debugConsoleEnabled)
                VStack(alignment: .leading, spacing: 6) {
                    Button("Bug report", action: exportReport).buttonStyle(.framed)
                    if let reportError { ErrorText(reportError) }
                    if let reportMessage { StatusLabel(.normal, reportMessage) }
                    Caption("Enregistre un fichier .log : version, système et derniers messages.")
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
            ResoLogger.ui.info("Launch at login : \(isEnabled ? "activé" : "désactivé")")
        } catch {
            ResoLogger.ui.error("Launch at login échoué : \(error.localizedDescription)")
            launchError = "Modification refusée par macOS. Vérifier Réglages Système, Général, Ouverture."
        }
    }

    private func exportReport() {
        (reportMessage, reportError) = (nil, nil)
        do {
            if try BugReporter.export(logs: debugConsole.entries) {
                reportMessage = "Bug report exporté à \(Measure.time(Date()))"
            }
        } catch {
            reportError = "Export impossible : \(error.localizedDescription)"
        }
    }
}

// MARK: - Onglet Profil par Wi-Fi

struct AutoSwitchSettingsTab: View {
    @EnvironmentObject var autoSwitchService: AutoSwitchService
    @EnvironmentObject var profileStore: ProfileStore

    private var autoSwitchProfiles: [NetworkProfile] {
        profileStore.profiles.filter { $0.isAutoSwitchEnabled }
    }

    var body: some View {
        SettingsPage {
            FormSection("Profil par Wi-Fi") {
                SettingToggle(
                    title: "Changer de profil selon le Wi-Fi",
                    detail: "Exemple : le Mac rejoint le Wi-Fi du studio, Reso applique le profil Studio.",
                    isOn: $autoSwitchService.isEnabled)
                if autoSwitchService.isEnabled {
                    SettingToggle(
                        title: "Afficher une notification à chaque changement",
                        isOn: $autoSwitchService.notificationsEnabled)
                }
                if let name = autoSwitchService.lastAutoSwitchedProfileName,
                   let date = autoSwitchService.lastAutoSwitchDate {
                    Text("Dernier changement : \(name), \(Measure.dayAndTime(date))")
                }
                LocationPermissionNotice()
            }

            FormSection("Wi-Fi associés") {
                if autoSwitchProfiles.isEmpty {
                    Text("Aucun Wi-Fi associé à un profil")
                    Caption("Modifier un profil, puis remplir la partie « Profil par Wi-Fi ».")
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

// MARK: - Onglet Mot de passe

struct PasswordSettingsTab: View {
    @EnvironmentObject var passwordVM: PasswordViewModel
    @EnvironmentObject var legacyRuleVM: LegacyRuleViewModel

    private var explanation: String {
        switch passwordVM.status {
        case .active:
            return "Reso change les réglages réseau et vide le cache DNS sans rien demander."
        case .outdated:
            return "L’autorisation vaut pour une autre version de Reso, ou un autre compte. En attendant, macOS peut demander le mot de passe."
        case .blocked:
            return "L’autoriser dans Réglages Système, Général, Ouverture et extensions. En attendant, macOS peut demander le mot de passe."
        case .notInstalled, .unsupported:
            return passwordVM.isPasswordRequired
                ? "macOS protège les réglages réseau de ce Mac. Appliquer un profil demande donc le mot de passe d’un administrateur."
                : "Sur ce compte, macOS laisse changer les réglages réseau librement. Seul le vidage du cache DNS demande le mot de passe."
        }
    }

    private static let facts = [
        ("Permet", "Changer les adresses, les DNS et les proxys, vider le cache DNS. Rien d’autre."),
        ("À qui", "À cette version de Reso, sur ce compte. Les autres apps n’y ont pas accès."),
        ("Durée", "Jusqu’à la prochaine version de Reso : macOS demandera alors le mot de passe une fois."),
        ("Risque", "Un programme malveillant déjà actif sur ce compte pourrait modifier les profils de Reso."),
    ]

    var body: some View {
        SettingsPage {
            FormSection("Mot de passe administrateur") {
                status
                Text(explanation).fixedSize(horizontal: false, vertical: true)
            }
            if passwordVM.status == .unsupported {
                Caption("L’autorisation permanente nécessite macOS 14, une puce Apple et une version publiée de Reso.")
            } else {
                DataSection("L’autorisation permanente") {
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

    /// Saisir le mot de passe est un choix, pas un défaut : texte sans symbole.
    @ViewBuilder
    private var status: some View {
        switch passwordVM.status {
        case .active:   StatusLabel(.normal, "Mot de passe non demandé").bold()
        case .outdated: StatusLabel(.alert, "Autorisation à renouveler").bold()
        case .blocked:  StatusLabel(.alert, "Autorisation bloquée par macOS").bold()
        case .notInstalled, .unsupported:
            Text(passwordVM.isPasswordRequired
                ? "Mot de passe demandé à chaque changement"
                : "Mot de passe demandé pour le cache DNS").bold()
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if passwordVM.status != .active {
                    ActionButton(
                        passwordVM.status == .notInstalled ? "Ne plus demander le mot de passe" : "Renouveler l’autorisation",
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
                    Button("Supprimer l’autorisation") { Task { await passwordVM.uninstall() } }
                        .buttonStyle(.framed)
                        .disabled(passwordVM.isWorking)
                }
            }
            Caption("macOS demande le mot de passe pour confirmer.")
            if let message = passwordVM.errorMessage { ErrorText(message) }
        }
    }
}
