import SwiftUI
@preconcurrency import ServiceManagement

// MARK: - SettingsView
// Fenêtre de préférences (⌘,) avec 3 onglets : Général, AutoSwitch, Privilèges.

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem {
                    Label("Général", systemImage: "gear")
                }

            AutoSwitchSettingsTab()
                .tabItem {
                    Label("AutoSwitch", systemImage: "arrow.triangle.2.circlepath")
                }

            PrivilegesSettingsTab()
                .tabItem {
                    Label("Privilèges", systemImage: "lock.shield")
                }
        }
        .frame(width: 520, height: 500)
        .background(DashboardTheme.background)
    }
}

// MARK: - Onglet Général

struct GeneralSettingsTab: View {

    @EnvironmentObject var debugConsole: DebugConsoleService
    @AppStorage(AppSettings.debugConsoleEnabledKey) private var debugConsoleEnabled = false
    @AppStorage(AppSettings.menuBarEnabledKey) private var menuBarEnabled: Bool = true

    @State private var launchAtLogin: Bool = {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }()

    @AppStorage(AppSettings.appearanceModeKey) private var appearanceRaw: String = AppearanceMode.auto.rawValue
    @AppStorage(AppSettings.historyMaxEntriesKey) private var historyMaxEntries: Int = AppSettings.defaultMaxEntries

    private var selectedAppearance: Binding<AppearanceMode> {
        Binding(
            get: { AppearanceMode(rawValue: appearanceRaw) ?? .auto },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SettingsCard("Démarrage") {
                    Toggle("Lancer Reso au démarrage", isOn: $launchAtLogin)
                        .foregroundStyle(DashboardTheme.textPrimary)
                        .onChange(of: launchAtLogin) { newValue in
                            toggleLaunchAtLogin(newValue)
                        }
                    Text("Reso démarre automatiquement à l'ouverture de session.")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }

                SettingsCard("Barre de menus") {
                    Toggle("Afficher Reso dans la barre de menus", isOn: $menuBarEnabled)
                        .foregroundStyle(DashboardTheme.textPrimary)
                    Text("Ajoute un raccourci Reso dans la barre de menus macOS pour accéder rapidement aux profils, interfaces et actions courantes.")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }

                SettingsCard("Apparence") {
                    HStack {
                        Text("Thème")
                            .foregroundStyle(DashboardTheme.textPrimary)
                        Spacer()
                        Picker("", selection: selectedAppearance) {
                            ForEach(AppearanceMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 240)
                    }
                    Text("Choisissez entre le mode clair, sombre ou automatique (suit les préférences système).")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }

                SettingsCard("Historique") {
                    Stepper(
                        "Entrées max : \(historyMaxEntries)",
                        value: $historyMaxEntries,
                        in: 5...200,
                        step: 5
                    )
                    .foregroundStyle(DashboardTheme.textPrimary)
                    Text("Nombre maximum d'entrées conservées dans l'historique d'application des profils.")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }

                SettingsCard("Widget") {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "rectangle.on.rectangle")
                            .font(.callout)
                            .foregroundStyle(DashboardTheme.accentText)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Widget Reso pour le Centre de notifications")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(DashboardTheme.textPrimary)
                            Text("Affiche l'interface active, l'adresse IP et les débits en temps réel. Disponible en 3 tailles (petit, moyen, grand).")
                                .font(.caption)
                                .foregroundStyle(DashboardTheme.textSecondary)
                            if #unavailable(macOS 14.0) {
                                HStack(spacing: 5) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(DashboardTheme.warning)
                                    Text("Requiert macOS 14 Sonoma ou supérieur.")
                                        .font(.caption2)
                                        .foregroundStyle(DashboardTheme.warning)
                                }
                            } else {
                                HStack(spacing: 5) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(DashboardTheme.success)
                                    Text("Compatible avec votre version de macOS. Ajoutez le widget via le Centre de notifications (⊕ en bas à gauche).")
                                        .font(.caption2)
                                        .foregroundStyle(DashboardTheme.textTertiary)
                                }
                            }
                        }
                    }
                }

                SettingsCard("Développeur") {
                    Toggle("Console de debug", isOn: $debugConsoleEnabled)
                        .foregroundStyle(DashboardTheme.textPrimary)
                    Text("Affiche un panneau de logs en bas de la fenêtre principale pour suivre les commandes exécutées.")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textTertiary)

                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Signaler un bug")
                                .foregroundStyle(DashboardTheme.textPrimary)
                            Text("Exporte un rapport contenant les informations système et les derniers logs.")
                                .font(.caption)
                                .foregroundStyle(DashboardTheme.textTertiary)
                        }
                        Spacer()
                        Button("Exporter le rapport") {
                            BugReporter.export(logs: debugConsole.entries)
                        }
                        .buttonStyle(DashboardSecondaryButtonStyle())
                        .help("Générer un fichier .log à joindre à votre rapport de bug")
                    }
                }
            }
            .padding(DashboardTheme.contentPadding)
        }
        .background(DashboardTheme.background)
    }

    private func toggleLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                ResoLogger.ui.info("Launch at login : \(enabled ? "activé" : "désactivé")")
            } catch {
                ResoLogger.ui.error("Launch at login échoué : \(error.localizedDescription)")
                launchAtLogin = !enabled
            }
        }
    }
}

// MARK: - Onglet AutoSwitch

struct AutoSwitchSettingsTab: View {
    @EnvironmentObject var autoSwitchService: AutoSwitchService
    @EnvironmentObject var profileStore: ProfileStore
    @AppStorage(AppSettings.autoSwitchCooldownKey) private var cooldown: Int = AppSettings.defaultCooldown

    private var autoSwitchProfiles: [NetworkProfile] {
        profileStore.profiles.filter { $0.isAutoSwitchEnabled }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Explication
                HStack(spacing: 10) {
                    Image(systemName: "info.circle.fill")
                        .font(.title3)
                        .foregroundStyle(DashboardTheme.accentText)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Changement automatique de profil")
                            .font(.callout.bold())
                            .foregroundStyle(DashboardTheme.textPrimary)
                        Text("Quand vous vous connectez à un réseau Wi-Fi, Reso peut automatiquement appliquer le profil associé à ce SSID. Configurez les SSIDs dans chaque profil.")
                            .font(.caption)
                            .foregroundStyle(DashboardTheme.textSecondary)
                    }
                }
                .glassCard()

                LocationPermissionNotice()

                SettingsCard("Configuration") {
                    Toggle("AutoSwitch activé", isOn: $autoSwitchService.isEnabled)
                        .foregroundStyle(DashboardTheme.textPrimary)

                    if autoSwitchService.isEnabled {
                        Toggle("Notifications", isOn: $autoSwitchService.notificationsEnabled)
                            .foregroundStyle(DashboardTheme.textPrimary)
                        Text("Affiche une notification macOS lors d'un changement automatique.")
                            .font(.caption)
                            .foregroundStyle(DashboardTheme.textTertiary)

                        Stepper(
                            "Cooldown : \(cooldown) s",
                            value: $cooldown,
                            in: 1...60
                        )
                        .foregroundStyle(DashboardTheme.textPrimary)
                        Text("Délai minimum entre deux applications automatiques de profil pour éviter les bascules rapides.")
                            .font(.caption)
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }

                if let name = autoSwitchService.lastAutoSwitchedProfileName,
                   let date = autoSwitchService.lastAutoSwitchDate {
                    SettingsCard("Dernier switch") {
                        HStack {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundStyle(DashboardTheme.accentText)
                            Text(name)
                                .foregroundStyle(DashboardTheme.textPrimary)
                            Spacer()
                            Text(date, style: .relative)
                                .font(.caption)
                                .foregroundStyle(DashboardTheme.textSecondary)
                        }
                    }
                }

                SettingsCard("Profils configurés (\(autoSwitchProfiles.count))") {
                    if autoSwitchProfiles.isEmpty {
                        VStack(spacing: 8) {
                            Text("Aucun profil avec AutoSwitch activé.")
                                .foregroundStyle(DashboardTheme.textTertiary)
                                .font(.callout)
                            Text("Pour activer l'AutoSwitch sur un profil, modifiez-le et activez « AutoSwitch » dans la section correspondante.")
                                .font(.caption)
                                .foregroundStyle(DashboardTheme.textTertiary)
                                .multilineTextAlignment(.center)
                        }
                    } else {
                        ForEach(autoSwitchProfiles) { profile in
                            HStack(spacing: 10) {
                                Image(systemName: profile.icon)
                                    .foregroundStyle(profile.profileColor.color)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(profile.name)
                                            .font(.callout.weight(.medium))
                                            .foregroundStyle(DashboardTheme.textPrimary)
                                        PillBadge(text: "P\(profile.autoSwitchPriority)", color: DashboardTheme.textSecondary)
                                    }
                                    Text(profile.autoSwitchSSIDs.joined(separator: ", "))
                                        .font(.caption)
                                        .foregroundStyle(DashboardTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .padding(DashboardTheme.contentPadding)
        }
        .background(DashboardTheme.background)
    }
}

// MARK: - Onglet Privilèges

struct PrivilegesSettingsTab: View {
    @EnvironmentObject var privilegeVM: PrivilegeViewModel

    @State private var includesProxy = false
    @State private var showUninstallConfirmation = false
    @State private var showTechnicalDetails = false

    private var isActive: Bool { privilegeVM.status.isActive }

    private var title: String {
        switch privilegeVM.status {
        case .notInstalled: return "Mot de passe demandé à chaque changement"
        case .outdated:     return "Accès rapide à mettre à jour"
        case .active:       return "Accès rapide actif"
        }
    }

    /// `sudo` autorise un compte, pas une app : la règle ne peut pas être réservée à Reso.
    private static let sharedAccessWarning =
        "Avec cette règle, tout programme de votre session peut changer adresses et DNS sans mot de passe, "
        + "et donc détourner votre trafic."

    private var explanation: String {
        switch privilegeVM.status {
        case .notInstalled:
            return "macOS exige un mot de passe administrateur pour modifier le réseau. "
                + "L'accès rapide, facultatif, évite de le saisir à chaque profil. " + Self.sharedAccessWarning
        case .outdated:
            return "La règle installée par une ancienne version est trop large ou ne fonctionne plus. "
                + "Reso ne l'utilise pas : mettez-la à jour ou supprimez-la. " + Self.sharedAccessWarning
        case .active(let includesProxy):
            return (includesProxy
                ? "Reso change adresses, DNS et proxys sans demander de mot de passe. "
                : "Reso change adresses et DNS sans demander de mot de passe. Il est demandé pour activer un proxy. ")
                + Self.sharedAccessWarning
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SettingsCard("Accès administrateur") {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: isActive ? "checkmark.shield.fill" : "lock.shield.fill")
                            .font(.title3)
                            .foregroundStyle(isActive ? DashboardTheme.success : DashboardTheme.warning)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title)
                                .font(.callout.bold())
                                .foregroundStyle(DashboardTheme.textPrimary)
                            Text(explanation)
                                .font(.caption)
                                .foregroundStyle(DashboardTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Toggle("Inclure l'activation des proxys", isOn: $includesProxy)
                        .tint(DashboardTheme.accent)
                    Text("Tout programme de votre session pourrait alors rediriger votre trafic web "
                         + "sans mot de passe. À n'activer que si vous changez souvent de proxy.")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        if privilegeVM.status != .active(includesProxy: includesProxy) {
                            Button(privilegeVM.status == .notInstalled ? "Activer l'accès rapide" : "Mettre à jour") {
                                Task { await privilegeVM.install(includesProxy: includesProxy) }
                            }
                            .buttonStyle(DashboardPrimaryButtonStyle())
                        }
                        if privilegeVM.status != .notInstalled {
                            Button("Désactiver") { showUninstallConfirmation = true }
                                .buttonStyle(DashboardDestructiveButtonStyle())
                        }
                        if privilegeVM.isWorking {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .disabled(privilegeVM.isWorking)
                }

                if let message = privilegeVM.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(DashboardTheme.destructive)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard()
                }

                DisclosureGroup(isExpanded: $showTechnicalDetails) {
                    VStack(alignment: .leading, spacing: 8) {
                        TechnicalDetailRow(
                            icon: "doc.text", title: "Fichier créé", value: QuickAccessInstaller.filePath)
                        TechnicalDetailRow(
                            icon: "terminal", title: "Règles autorisées pour votre utilisateur",
                            value: QuickAccessRules.lines(uid: getuid(), includesProxy: includesProxy)
                                .dropFirst().joined(separator: "\n"))
                        TechnicalDetailRow(
                            icon: "eye", title: "Vérifier", value: "sudo cat \(QuickAccessInstaller.filePath)")
                        TechnicalDetailRow(
                            icon: "trash", title: "Supprimer à la main", value: "sudo rm \(QuickAccessInstaller.filePath)")
                    }
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Label("Détails techniques", systemImage: "info.circle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DashboardTheme.accentText)
                }
                .padding(.horizontal, DashboardTheme.contentPadding)
                .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.2), value: showTechnicalDetails)
            }
            .padding(DashboardTheme.contentPadding)
        }
        .background(DashboardTheme.background)
        .task { await privilegeVM.refresh() }
        .onChange(of: privilegeVM.status) { syncToggle($0) }
        .onAppear { syncToggle(privilegeVM.status) }
        .confirmationDialog(
            "Désactiver l'accès rapide ?",
            isPresented: $showUninstallConfirmation,
            titleVisibility: .visible
        ) {
            Button("Désactiver", role: .destructive) {
                Task { await privilegeVM.uninstall() }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Votre mot de passe administrateur sera demandé à chaque application de profil.")
        }
    }

    private func syncToggle(_ status: QuickAccessStatus) {
        if case .active(let installed) = status { includesProxy = installed }
    }
}

// MARK: - SettingsCard (reusable glass card for settings)

struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(DashboardTheme.accent.opacity(0.5))
                    .frame(width: 2, height: 10)
                Text(title.uppercased())
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(DashboardTheme.textTertiary)
            }

            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()
        }
    }
}

// MARK: - TechnicalDetailRow

private struct TechnicalDetailRow: View {
    let icon: String
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(DashboardTheme.accent.opacity(0.7))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DashboardTheme.textSecondary)
                Text(value)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(DashboardTheme.textTertiary)
                    .textSelection(.enabled)
            }
        }
    }
}
