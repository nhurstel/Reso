import SwiftUI
@preconcurrency import ServiceManagement

// MARK: - SettingsView
// Fenêtre de réglages (⌘,) : Général, Profil par Wi-Fi, Accès administrateur.

struct SettingsView: View {
    enum Tab: CaseIterable {
        case general, autoSwitch, privileges

        var title: String {
            switch self {
            case .general:    return "Général"
            case .autoSwitch: return "Profil par Wi-Fi"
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

// MARK: - Onglet Accès administrateur

struct PrivilegesSettingsTab: View {
    @EnvironmentObject var privilegeVM: PrivilegeViewModel

    @State private var includesProxy = false
    @State private var isUninstalling = false
    @State private var showUninstallConfirmation = false
    @State private var showTechnicalDetails = false

    private static let detailsID = "details"
    private var explanation: String {
        switch privilegeVM.status {
        case .notInstalled:
            return "macOS protège les réglages réseau. Reso demande donc le mot de passe administrateur "
                + "pour appliquer un profil ou changer une adresse. Une autorisation permanente évite cette saisie."
        case .outdated:
            return "L’autorisation vient d’une ancienne version de Reso ou ne fonctionne plus. "
                + "Reso ne l’utilise pas et demande le mot de passe. La renouveler, ou la supprimer."
        case .active(let includesProxy):
            return includesProxy
                ? "Reso applique les profils et change les adresses directement, proxys compris."
                : "Reso applique les profils et change les adresses directement. "
                    + "Le mot de passe reste demandé pour activer un proxy."
        }
    }

    /// Décrit l'autorisation que le bouton donnerait, donc selon la case « proxys ».
    private var facts: [(title: String, text: String)] {
        [
            ("Permet", (includesProxy
                ? "Changer les adresses IP, les DNS et les proxys."
                : "Changer les adresses IP et les DNS, désactiver un proxy.")
                + " Aucun autre droit administrateur."),
            ("À qui", "À Reso, mais aussi à toutes les autres apps ouvertes avec ce compte. "
                + "macOS ne permet pas de la réserver à Reso."),
            ("Risque", includesProxy
                ? "Une app malveillante pourrait, sans prévenir, faire passer la connexion par un serveur pirate."
                : "Une app malveillante pourrait, sans prévenir, changer les DNS et mener vers de faux sites."),
            ("Durée", "Jusqu’à sa suppression, possible ici à tout moment. "
                + "Mettre Reso à la corbeille ne la supprime pas.")
        ]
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
            FormSection("Mot de passe administrateur") {
                status
                Text(explanation).fixedSize(horizontal: false, vertical: true)
            }

            DataSection("L’autorisation permanente") {
                ForEach(facts, id: \.title) { fact in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(fact.title).bold().frame(width: 60, alignment: .leading)
                        Text(fact.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 5)
                    .accessibilityElement(children: .combine)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                SettingToggle(
                    title: "Autoriser aussi les proxys",
                    detail: "Inutile si aucun profil n’utilise de proxy.",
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
            "Supprimer l’autorisation ?",
            isPresented: $showUninstallConfirmation,
            titleVisibility: .visible
        ) {
            Button("Supprimer l’autorisation", role: .destructive, action: uninstall)
            Button("Conserver l’autorisation", role: .cancel) {}
        } message: {
            Text("Reso demandera de nouveau le mot de passe administrateur à chaque changement.")
        }
    }

    /// Un accès non installé n'est pas un défaut : texte sans symbole.
    @ViewBuilder
    private var status: some View {
        switch privilegeVM.status {
        case .notInstalled: Text("Mot de passe demandé à chaque changement").bold()
        case .outdated:     StatusLabel(.alert, "Autorisation à renouveler").bold()
        case .active:       StatusLabel(.normal, "Mot de passe non demandé").bold()
        }
    }

    private var installTitle: String {
        switch privilegeVM.status {
        case .notInstalled: return "Ne plus demander le mot de passe"
        case .outdated:     return "Renouveler l’autorisation"
        case .active:       return "Modifier l’autorisation"
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if privilegeVM.status != .active(includesProxy: includesProxy) {
                    let isBusy = privilegeVM.isWorking && !isUninstalling
                    ActionButton(installTitle, isBusy: isBusy) {
                        Task { await privilegeVM.install(includesProxy: includesProxy) }
                    }
                    .buttonStyle(.prominent)
                    .disabled(privilegeVM.isWorking && !isBusy)
                }
                if privilegeVM.status != .notInstalled {
                    ActionButton("Supprimer l’autorisation…", isBusy: isUninstalling) { showUninstallConfirmation = true }
                        .buttonStyle(.framed)
                        .disabled(privilegeVM.isWorking && !isUninstalling)
                }
            }
            Caption(privilegeVM.status == .notInstalled
                ? "macOS demande le mot de passe une dernière fois."
                : "macOS demande le mot de passe pour confirmer.")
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
