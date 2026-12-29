import SwiftUI
@preconcurrency import ServiceManagement

// MARK: - SettingsView
// Fenêtre de réglages (⌘,) : Général, Application automatique, Accès administrateur.

struct SettingsView: View {
    enum Tab: CaseIterable {
        case general, autoSwitch, privileges

        var title: String {
            switch self {
            case .general:    return "Général"
            case .autoSwitch: return "Application automatique"
            case .privileges: return "Accès administrateur"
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
            case .privileges: PrivilegesSettingsTab()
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

/// Nom du réglage, puis conséquence et valeur par défaut.
private struct SettingToggle: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Caption(detail)
            }
        }
        .toggleStyle(.square)
    }
}

private struct SettingStepper: View {
    let title: String
    let detail: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Stepper(title, value: $value, in: range, step: step)
            Caption(detail)
        }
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

    private var widgetNote: String {
        if #available(macOS 14.0, *) {
            return "Ajout depuis le Centre de notifications, commande « Modifier les widgets »."
        }
        return "macOS 14 ou version ultérieure requis."
    }

    var body: some View {
        SettingsPage {
            FormSection("Démarrage") {
                VStack(alignment: .leading, spacing: 4) {
                    SettingToggle(
                        title: "Lancer Reso à l’ouverture de session",
                        detail: "Reso démarre après la connexion au compte macOS. Par défaut : désactivé.",
                        isOn: Binding(get: { launchesAtLogin }, set: setLaunchAtLogin))
                    if let launchError { ErrorText(launchError) }
                }
                SettingToggle(
                    title: "Afficher Reso dans la barre des menus",
                    detail: "Adresses IP et profils accessibles sans ouvrir la fenêtre. Par défaut : activé.",
                    isOn: $menuBarEnabled)
            }

            FormSection("Thème") {
                RadioGroup(
                    label: "Thème", options: AppearanceMode.allCases,
                    selection: selectedAppearance, title: \.label)
                Caption("Le mode automatique suit le réglage du système. Par défaut : automatique.")
            }

            FormSection("Historique") {
                SettingStepper(
                    title: "Nombre maximal d’entrées : \(historyMaxEntries)",
                    detail: "De 5 à 200. Les entrées les plus anciennes sont supprimées. Par défaut : \(AppSettings.defaultMaxEntries).",
                    value: $historyMaxEntries, range: 5...200, step: 5)
            }

            FormSection("Widget") {
                Text("Interface active, adresse IP, débit et profils favoris, en trois tailles.")
                    .fixedSize(horizontal: false, vertical: true)
                Caption(widgetNote)
            }

            FormSection("Diagnostic de l’application") {
                SettingToggle(
                    title: "Afficher la console",
                    detail: "Journal des commandes exécutées, en bas de la fenêtre. Par défaut : désactivé.",
                    isOn: $debugConsoleEnabled)
                VStack(alignment: .leading, spacing: 6) {
                    Button("Exporter bug report", action: exportReport).buttonStyle(.framed)
                    if let reportError { ErrorText(reportError) }
                    if let reportMessage { StatusLabel(.normal, reportMessage) }
                    Caption("Fichier .log : informations système et derniers messages du journal.")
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

// MARK: - Onglet Application automatique

struct AutoSwitchSettingsTab: View {
    @EnvironmentObject var autoSwitchService: AutoSwitchService
    @EnvironmentObject var profileStore: ProfileStore
    @AppStorage(AppSettings.autoSwitchCooldownKey) private var cooldown: Int = AppSettings.defaultCooldown

    private var autoSwitchProfiles: [NetworkProfile] {
        profileStore.profiles.filter { $0.isAutoSwitchEnabled }
    }

    var body: some View {
        SettingsPage {
            FormSection("Réseaux Wi-Fi") {
                SettingToggle(
                    title: "Appliquer le profil associé au réseau Wi-Fi",
                    detail: "Reso change de profil dès la connexion au réseau. Par défaut : activé.",
                    isOn: $autoSwitchService.isEnabled)
                if autoSwitchService.isEnabled {
                    SettingToggle(
                        title: "Afficher une notification",
                        detail: "macOS affiche une notification à chaque changement de profil automatique. Par défaut : activé.",
                        isOn: $autoSwitchService.notificationsEnabled)
                    SettingStepper(
                        title: "Délai minimal : \(cooldown) s",
                        detail: "Temps entre deux applications pour un même réseau, de 1 à 60 s. Par défaut : \(AppSettings.defaultCooldown) s.",
                        value: $cooldown, range: 1...60)
                }
                if let name = autoSwitchService.lastAutoSwitchedProfileName,
                   let date = autoSwitchService.lastAutoSwitchDate {
                    Text("Dernière application : \(name), \(Measure.dayAndTime(date))")
                }
                LocationPermissionNotice()
            }

            FormSection("Profils associés : \(autoSwitchProfiles.count)") {
                if autoSwitchProfiles.isEmpty {
                    Text("Aucun profil associé à un réseau Wi-Fi")
                    Caption("Modifier un profil, puis remplir la section Application automatique.")
                } else {
                    VStack(spacing: 0) { ForEach(autoSwitchProfiles, content: row) }
                        .padding(.top, -12)
                }
            }
        }
    }

    private func row(_ profile: NetworkProfile) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ProfileIcon(icon: profile.icon, color: profile.profileColor)
            VStack(alignment: .leading, spacing: 3) {
                Text(profile.name)
                Text(profile.autoSwitchSSIDs.joined(separator: ", ")).caption()
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Text("Priorité : \(profile.autoSwitchPriority)")
        }
        .padding(.vertical, DashboardTheme.rowSpacing)
        .overlay(alignment: .bottom) { Rule() }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Onglet Accès administrateur

struct PrivilegesSettingsTab: View {
    @EnvironmentObject var privilegeVM: PrivilegeViewModel

    @State private var includesProxy = false
    @State private var isUninstalling = false
    @State private var showUninstallConfirmation = false
    @State private var showTechnicalDetails = false

    private static let detailsID = "details"
    private static let sharedAccessWarning =
        "Risque : avec l’accès rapide, tout programme de la session peut modifier adresses et DNS "
        + "sans mot de passe, donc détourner le trafic."

    private var explanation: String {
        switch privilegeVM.status {
        case .notInstalled:
            return "macOS exige un mot de passe administrateur pour modifier les réglages réseau. "
                + "L’accès rapide, facultatif, évite cette saisie à chaque application de profil."
        case .outdated:
            return "La règle installée par une version antérieure est trop permissive ou ne fonctionne plus. "
                + "Reso ne l’utilise pas. Mettre à jour ou désactiver l’accès rapide."
        case .active(let includesProxy):
            return includesProxy
                ? "Adresses, DNS et proxys modifiables sans mot de passe."
                : "Adresses et DNS modifiables sans mot de passe. Mot de passe requis pour activer un proxy."
        }
    }

    var body: some View {
        ScrollViewReader { scroll in
            page.onChange(of: showTechnicalDetails) { isExpanded in
                guard isExpanded else { return }
                // Le contenu se déplie sous le bas de la fenêtre : sans défilement, rien ne semble se passer.
                // Au tour suivant, une fois sa hauteur connue.
                Task { scroll.scrollTo(Self.detailsID, anchor: .bottom) }
            }
        }
    }

    private var page: some View {
        SettingsPage {
            FormSection("Accès rapide") {
                status
                Text(explanation).fixedSize(horizontal: false, vertical: true)
                Text(Self.sharedAccessWarning).fixedSize(horizontal: false, vertical: true)
                SettingToggle(
                    title: "Inclure les proxys",
                    detail: "Risque : tout programme de la session peut alors rediriger le trafic web sans mot de passe. "
                        + "Utile seulement si le proxy change souvent. Par défaut : désactivé.",
                    isOn: $includesProxy)
                .disabled(privilegeVM.isWorking)
                controls
                if let message = privilegeVM.errorMessage { ErrorText(message) }
            }

            DisclosureGroup(isExpanded: $showTechnicalDetails) {
                VStack(alignment: .leading, spacing: DashboardTheme.paragraphSpacing) {
                    detail("Fichier créé", QuickAccessInstaller.filePath)
                    detail(
                        "Règles sudoers pour cet utilisateur",
                        QuickAccessRules.lines(uid: getuid(), includesProxy: includesProxy)
                            .dropFirst().joined(separator: "\n"))
                    detail("Vérification", "sudo cat \(QuickAccessInstaller.filePath)")
                    detail("Suppression manuelle", "sudo rm \(QuickAccessInstaller.filePath)")
                }
                .padding(.top, DashboardTheme.titleSpacing)
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Text("Détails techniques").bold()
            }
            .disclosureGroupStyle(.row)
            .id(Self.detailsID)
        }
        .task { await privilegeVM.refresh() }
        .onChange(of: privilegeVM.status) { syncToggle($0) }
        .onAppear { syncToggle(privilegeVM.status) }
        .confirmationDialog(
            "Désactiver l’accès rapide ?",
            isPresented: $showUninstallConfirmation,
            titleVisibility: .visible
        ) {
            Button("Désactiver l’accès rapide", role: .destructive, action: uninstall)
            Button("Conserver l’accès rapide", role: .cancel) {}
        } message: {
            Text("Le mot de passe administrateur sera demandé à chaque application de profil.")
        }
    }

    /// Un accès non installé n'est pas un défaut : texte sans symbole.
    @ViewBuilder
    private var status: some View {
        switch privilegeVM.status {
        case .notInstalled: Text("Accès rapide désactivé").bold()
        case .outdated:     StatusLabel(.alert, "Accès rapide à mettre à jour")
        case .active:       StatusLabel(.normal, "Accès rapide actif").bold()
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if privilegeVM.status != .active(includesProxy: includesProxy) {
                let isBusy = privilegeVM.isWorking && !isUninstalling
                ActionButton(
                    privilegeVM.status == .notInstalled ? "Activer l’accès rapide" : "Mettre à jour l’accès rapide",
                    isBusy: isBusy
                ) {
                    Task { await privilegeVM.install(includesProxy: includesProxy) }
                }
                .buttonStyle(.prominent)
                .disabled(privilegeVM.isWorking && !isBusy)
            }
            if privilegeVM.status != .notInstalled {
                ActionButton("Désactiver l’accès rapide…", isBusy: isUninstalling) { showUninstallConfirmation = true }
                    .buttonStyle(.framed)
                    .disabled(privilegeVM.isWorking && !isUninstalling)
            }
        }
    }

    private func uninstall() {
        isUninstalling = true
        Task {
            await privilegeVM.uninstall()
            isUninstalling = false
        }
    }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            MonoText(value).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func syncToggle(_ status: QuickAccessStatus) {
        if case .active(let installed) = status { includesProxy = installed }
    }
}
