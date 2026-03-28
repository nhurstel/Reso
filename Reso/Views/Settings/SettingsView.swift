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
                            .foregroundStyle(DashboardTheme.accent)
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
                        .foregroundStyle(DashboardTheme.accent)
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
                                .foregroundStyle(DashboardTheme.accent)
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

    @State private var isInstallingSudoers = false
    @State private var isRemovingSudoers = false
    @State private var showUninstallConfirmation = false
    @State private var statusMessage: String?
    @State private var isError = false
    @State private var showTechnicalDetails = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Explication utilisateur
                HStack(spacing: 10) {
                    Image(systemName: privilegeVM.isSudoersConfigured ? "checkmark.shield.fill" : "lock.shield.fill")
                        .font(.title3)
                        .foregroundStyle(privilegeVM.isSudoersConfigured ? DashboardTheme.success : DashboardTheme.warning)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(privilegeVM.isSudoersConfigured ? "Accès rapide configuré" : "Configuration recommandée")
                            .font(.callout.bold())
                            .foregroundStyle(DashboardTheme.textPrimary)
                        Text(privilegeVM.isSudoersConfigured
                             ? "Reso peut modifier votre réseau sans demander de mot de passe à chaque fois."
                             : "Reso a besoin de permissions administrateur pour modifier le réseau. Configurez l'accès rapide pour ne plus avoir de popup à chaque utilisation.")
                            .font(.caption)
                            .foregroundStyle(DashboardTheme.textSecondary)
                    }
                }
                .glassCard()

                SettingsCard("Accès administrateur") {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                StatusDot(color: privilegeVM.isSudoersConfigured ? DashboardTheme.success : DashboardTheme.warning, isActive: privilegeVM.isSudoersConfigured)
                                Text(privilegeVM.isSudoersConfigured ? "Accès rapide actif" : "Accès standard (prompt à chaque fois)")
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(DashboardTheme.textPrimary)
                            }
                        }
                        Spacer()
                        if privilegeVM.isSudoersConfigured {
                            Button("Désactiver") {
                                showUninstallConfirmation = true
                            }
                            .buttonStyle(DashboardDestructiveButtonStyle())
                            .disabled(isRemovingSudoers)
                            .help("Désactiver l'accès rapide — un mot de passe admin sera demandé à chaque action")
                        } else {
                            Button("Activer l'accès rapide") {
                                installSudoers()
                            }
                            .buttonStyle(DashboardPrimaryButtonStyle())
                            .disabled(isInstallingSudoers)
                            .help("Un seul mot de passe maintenant, puis plus jamais")
                        }
                    }
                    Text("Votre mot de passe administrateur sera demandé une seule fois pour configurer l'accès. Ensuite, Reso pourra appliquer les profils réseau instantanément.")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }

                // Détails techniques (transparent pour les utilisateurs avancés)
                DisclosureGroup(isExpanded: $showTechnicalDetails) {
                    VStack(alignment: .leading, spacing: 8) {
                        SudoersDetailRow(
                            icon: "doc.text",
                            title: "Fichier créé",
                            value: "/etc/sudoers.d/reso"
                        )
                        SudoersDetailRow(
                            icon: "terminal",
                            title: "Commandes autorisées",
                            value: "networksetup — 15 sous-commandes spécifiques (IP, DNS, proxy, DHCP)"
                        )
                        SudoersDetailRow(
                            icon: "person.fill",
                            title: "Périmètre",
                            value: "Votre utilisateur uniquement, sans mot de passe pour ces commandes"
                        )
                        SudoersDetailRow(
                            icon: "trash",
                            title: "Supprimer manuellement",
                            value: "sudo rm /etc/sudoers.d/reso  (ou bouton « Désactiver »)"
                        )
                        SudoersDetailRow(
                            icon: "eye",
                            title: "Vérifier",
                            value: "cat /etc/sudoers.d/reso  dans le Terminal"
                        )
                    }
                    .padding(.top, 8)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.caption)
                            .foregroundStyle(DashboardTheme.accent)
                        Text("Détails techniques")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DashboardTheme.accent)
                    }
                }
                .padding(.horizontal, DashboardTheme.contentPadding)
                .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.2), value: showTechnicalDetails)

                if let message = statusMessage {
                    HStack(spacing: 8) {
                        Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(isError ? DashboardTheme.destructive : DashboardTheme.success)
                        Text(message)
                            .font(.callout)
                            .foregroundStyle(DashboardTheme.textPrimary)
                    }
                    .glassCard()
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(DashboardTheme.contentPadding)
        }
        .background(DashboardTheme.background)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.3), value: statusMessage)
        .confirmationDialog(
            "Désactiver l'accès rapide ?",
            isPresented: $showUninstallConfirmation,
            titleVisibility: .visible
        ) {
            Button("Désactiver", role: .destructive) {
                removeSudoers()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Vous devrez saisir votre mot de passe administrateur à chaque application de profil réseau.")
        }
    }

    // MARK: - Helpers

    private func installSudoers() {
        isInstallingSudoers = true
        statusMessage = nil
        Task {
            do {
                try await SudoersManager.install()
                privilegeVM.isSudoersConfigured = true
                privilegeVM.showSudoersSetupBanner = false
                showStatus("Accès rapide activé avec succès", error: false)
            } catch AppError.privilegeRequired {
                // Utilisateur a annulé
            } catch {
                showStatus(error.localizedDescription, error: true)
            }
            isInstallingSudoers = false
        }
    }

    private func removeSudoers() {
        isRemovingSudoers = true
        statusMessage = nil
        Task {
            do {
                try await SudoersManager.uninstall()
                privilegeVM.isSudoersConfigured = false
                showStatus("Accès rapide désactivé", error: false)
            } catch AppError.privilegeRequired {
                // Utilisateur a annulé
            } catch {
                showStatus(error.localizedDescription, error: true)
            }
            isRemovingSudoers = false
        }
    }

    private func showStatus(_ message: String, error: Bool) {
        statusMessage = message
        isError = error
        Task {
            try? await Task.sleep(for: .seconds(4))
            statusMessage = nil
        }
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

// MARK: - SudoersDetailRow

private struct SudoersDetailRow: View {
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
