import SwiftUI

// MARK: - MainView

struct MainView: View {
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var privilegeVM: PrivilegeViewModel
    @AppStorage(AppSettings.hasSeenOnboardingKey) private var hasSeenOnboarding = false
    @AppStorage(AppSettings.debugConsoleEnabledKey) private var debugConsoleEnabled = false
    @State private var showOnboarding = false

    var body: some View {
        VStack(spacing: 0) {
            // Dans la mise en page, pas en surimpression : ces bandeaux restent affichés
            // jusqu'à une action et masqueraient les boutons d'en-tête.
            if privilegeVM.showsBanner {
                QuickAccessBanner()
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            StorageIssueBanner(store: vm.services.profileStore, title: "Profils")
            StorageIssueBanner(store: vm.services.historyStore, title: "Historique")
            StorageIssueBanner(store: vm.services.wolStore, title: "Appareils Wake-on-LAN")
            HStack(spacing: 0) {
                DashboardSidebar()
                DetailContainer()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if debugConsoleEnabled {
                DashboardDivider()
                DebugConsoleView()
            }
        }
        .background {
            DashboardTheme.background
                .ignoresSafeArea()
        }
        .sheet(isPresented: $profileVM.showProfileForm) {
            ProfileFormView(
                viewModel: ProfileFormViewModel(editing: profileVM.profileToEdit),
                onSave: { profileVM.saveProfile($0) },
                onCancel: { profileVM.showProfileForm = false }
            )
        }
        .modifier(ImportConfirmation())
        .animation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85), value: privilegeVM.showsBanner)
        .task { await privilegeVM.refresh() }
        .overlay(alignment: .bottom) {
            FeedbackBanner()
        }
        .onAppear {
            if !hasSeenOnboarding {
                showOnboarding = true
            }
        }
        .sheet(isPresented: $showOnboarding) {
            WelcomeSheet()
        }
    }
}

// MARK: - Dashboard Sidebar

struct DashboardSidebar: View {
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var networkService: NetworkService

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Logo header
            HStack(spacing: 12) {
                ResoLogo(size: 40)
                    .shadow(color: DashboardTheme.brandCorail.opacity(0.45), radius: 12, x: 0, y: 0)
                Text("reso")
                    .font(.title2.weight(.semibold))
                    .tracking(3)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [DashboardTheme.brandCorail, DashboardTheme.brandPeach],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(.ultraThinMaterial)
            .overlay(alignment: .bottom) {
                DashboardDivider()
            }

            // Navigation
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    SectionHeader("Réseau")
                    DashboardSidebarRow(item: .interfaces)
                        .help("Voir et gérer les interfaces réseau de votre Mac")
                    DashboardSidebarRow(item: .profiles)
                        .help("Gérer vos profils de configuration réseau")
                    DashboardSidebarRow(item: .comparison)
                        .help("Comparer deux profils côte à côte")

                    SectionHeader("Outils")
                    DashboardSidebarRow(item: .diagnostics)
                        .help("Outils de diagnostic : Ping, DNS Lookup, IP Externe")
                    DashboardSidebarRow(item: .scanner)
                        .help("Découvrir les appareils sur votre réseau local")
                    DashboardSidebarRow(item: .monitoring)
                        .help("Monitoring temps réel : débit, latence, perte de paquets")

                    SectionHeader("Système")
                    DashboardSidebarRow(item: .logs)
                        .help("Historique des profils appliqués")
                }
                .padding(.bottom, 8)
            }

            Spacer()

            // Network status + refresh
            VStack(spacing: 6) {
                networkStatusPill
                    .frame(maxWidth: .infinity)

                Button {
                    networkService.refresh()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                            .rotationEffect(.degrees(networkService.isRefreshing ? 360 : 0))
                            .animation(DashboardTheme.prefersReducedMotion ? nil : (networkService.isRefreshing ? .linear(duration: 1).repeatForever(autoreverses: false) : .default), value: networkService.isRefreshing)
                        Text("Actualiser")
                            .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(DashboardTheme.accentText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(DashboardTheme.accentDim, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(DashboardTheme.accent.opacity(0.2), lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
                .help("Rafraîchir la liste des interfaces réseau")
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)

            // Copyright — lu depuis Info.plist (source unique avec "À propos de Reso")
            VStack(spacing: 2) {
                Text("version : \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DashboardTheme.textTertiary)
                Text(Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String ?? "")
                    .font(.system(size: 9, weight: .regular))
                    .foregroundStyle(DashboardTheme.textTertiary.opacity(0.7))
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 8)
        }
        .frame(width: DashboardTheme.sidebarWidth)
        .glassSurface()
    }

    private var networkStatusPill: some View {
        let activeCount = networkService.interfaces.filter(\.isActive).count
        let total = networkService.interfaces.count
        return HStack(spacing: 6) {
            StatusDot(color: activeCount > 0 ? DashboardTheme.success : DashboardTheme.textTertiary, isActive: activeCount > 0, size: 6)
            Text("\(activeCount)/\(total) interfaces actives")
                .font(.caption2)
                .foregroundStyle(DashboardTheme.textSecondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DashboardTheme.inputFill, lineWidth: 0.5))
    }
}

// MARK: - Sidebar Row

struct DashboardSidebarRow: View {
    let item: SidebarItem
    @EnvironmentObject var vm: MainViewModel
    @State private var isHovered = false

    private var isSelected: Bool {
        vm.selectedSidebarItem == item
    }

    var body: some View {
        Button {
            withAnimation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
                vm.selectedSidebarItem = item
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(isSelected ? DashboardTheme.accent.opacity(0.15) : (isHovered ? DashboardTheme.subtleBorder : .clear))
                        .frame(width: 30, height: 30)
                    Image(systemName: item.icon)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isSelected ? DashboardTheme.accentText : DashboardTheme.textSecondary)
                }

                Text(item.title)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? DashboardTheme.textPrimary : DashboardTheme.textSecondary)

                Spacer()

                if isSelected {
                    Circle()
                        .fill(DashboardTheme.accent)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected ? DashboardTheme.accent.opacity(0.08) : (isHovered ? DashboardTheme.hoverFill : .clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Detail container

struct DetailContainer: View {
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var networkService: NetworkService

    var body: some View {
        Group {
            switch vm.selectedSidebarItem {
            case .interfaces:
                InterfaceListView()
                    .transition(.opacity)
            case .profiles:
                ProfileListView()
                    .transition(.opacity)
            case .comparison:
                ProfileComparisonView()
                    .transition(.opacity)
            case .diagnostics:
                DiagnosticView()
                    .transition(.opacity)
            case .scanner:
                LANScannerView(networkService: networkService, wolStore: vm.wolStore)
                    .transition(.opacity)
            case .monitoring:
                MonitoringDashboardView()
                    .transition(.opacity)
            case .logs:
                HistoryListView()
                    .transition(.opacity)
            }
        }
        .animation(DashboardTheme.prefersReducedMotion ? nil : .easeInOut(duration: 0.2), value: vm.selectedSidebarItem)
        .background(DashboardTheme.background)
    }
}

// MARK: - Placeholder

struct PlaceholderView: View {
    let title: String
    let icon: String
    let description: String
    var actionLabel: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(DashboardTheme.accent.opacity(0.08))
                    .frame(width: 90, height: 90)
                Image(systemName: icon)
                    .font(.system(size: 36))
                    .foregroundStyle(DashboardTheme.accent.opacity(0.6))
                    .symbolRenderingMode(.hierarchical)
            }
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(DashboardTheme.textPrimary)
            Text(description)
                .foregroundStyle(DashboardTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
                .font(.callout)
            if let label = actionLabel, let act = action {
                Button(label, action: act)
                    .buttonStyle(DashboardPrimaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DashboardTheme.background)
        .transition(DashboardTheme.prefersReducedMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
    }
}

// MARK: - Feedback banner (glass)

struct FeedbackBanner: View {
    @EnvironmentObject var profileVM: ProfileViewModel

    var body: some View {
        Group {
            if let msg = profileVM.applySuccess {
                banner(msg, color: DashboardTheme.success, icon: "checkmark.circle.fill")
            } else if let msg = profileVM.applyError {
                banner(msg, color: DashboardTheme.destructive, icon: "xmark.circle.fill", closable: true)
            }
        }
        .animation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8), value: profileVM.applySuccess)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8), value: profileVM.applyError)
        .onChange(of: profileVM.applySuccess) { newValue in
            guard let msg = newValue, !msg.isEmpty else { return }
            NSAccessibility.post(
                element: NSApp as AnyObject,
                notification: .announcementRequested,
                userInfo: [
                    NSAccessibility.NotificationUserInfoKey.announcement: msg,
                    NSAccessibility.NotificationUserInfoKey.priority: NSAccessibilityPriorityLevel.high.rawValue
                ]
            )
        }
        .onChange(of: profileVM.applyError) { newValue in
            guard let msg = newValue, !msg.isEmpty else { return }
            NSAccessibility.post(
                element: NSApp as AnyObject,
                notification: .announcementRequested,
                userInfo: [
                    NSAccessibility.NotificationUserInfoKey.announcement: msg,
                    NSAccessibility.NotificationUserInfoKey.priority: NSAccessibilityPriorityLevel.high.rawValue
                ]
            )
        }
    }

    @ViewBuilder
    private func banner(_ msg: String, color: Color, icon: String, closable: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(msg)
                .font(.callout)
                .foregroundStyle(DashboardTheme.textPrimary)
                .textSelection(.enabled)
            if closable {
                Button { profileVM.dismissFeedback() } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(DashboardTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Fermer le message")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .glassCard(padding: 0, cornerRadius: 12)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .glowBorder(color: color, cornerRadius: 12)
        .padding(.bottom, 16)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - Import confirmation

/// Rien n'est ajouté avant que l'utilisateur ait vu le contenu du fichier.
private struct ImportConfirmation: ViewModifier {
    @EnvironmentObject var profileVM: ProfileViewModel

    private var isPresented: Binding<Bool> {
        Binding(get: { profileVM.pendingImport != nil }, set: { if !$0 { profileVM.pendingImport = nil } })
    }

    func body(content: Content) -> some View {
        content.sheet(isPresented: isPresented) {
            if let preview = profileVM.pendingImport {
                ImportReview(
                    preview: preview,
                    onImport: { profileVM.confirmImport() },
                    onCancel: { profileVM.pendingImport = nil })
            }
        }
    }
}

struct ImportReview: View {
    let preview: ProfileImport.Preview
    let onImport: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Importer des profils")
                .font(.title3.bold())
                .foregroundStyle(DashboardTheme.textPrimary)
            Text("Un profil décide par où passe votre trafic. N'importez que des adresses que vous reconnaissez.")
                .font(.callout)
                .foregroundStyle(DashboardTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(preview.profiles) { profile in
                        entry(profile.name, ProfileImport.details(of: profile))
                    }
                    ForEach(Array(preview.rejected.enumerated()), id: \.offset) { _, rejected in
                        entry("\(rejected.name) — ignoré", [rejected.reason], isRejected: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text("AutoSwitch est désactivé sur les profils importés.")
                .font(.caption)
                .foregroundStyle(DashboardTheme.textTertiary)
            HStack {
                Spacer()
                Button("Annuler", action: onCancel)
                    .buttonStyle(DashboardSecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                if !preview.profiles.isEmpty {
                    Button("Importer \(preview.profiles.count) profil(s)", action: onImport)
                        .buttonStyle(DashboardPrimaryButtonStyle())
                }
            }
        }
        .padding(DashboardTheme.contentPadding)
        .frame(width: 480, height: 440)
        .background(DashboardTheme.background)
    }

    private func entry(_ title: String, _ details: [String], isRejected: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.callout.bold())
                .foregroundStyle(isRejected ? DashboardTheme.destructive : DashboardTheme.textPrimary)
            ForEach(Array(details.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 12, cornerRadius: 10)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Quick access banner

struct QuickAccessBanner: View {
    @EnvironmentObject var privilegeVM: PrivilegeViewModel

    private var isOutdated: Bool { privilegeVM.status == .outdated }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.title3)
                .foregroundStyle(DashboardTheme.warning)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(isOutdated ? "Accès rapide à mettre à jour" : "Éviter le mot de passe à chaque profil")
                    .font(.callout.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)
                Text(privilegeVM.errorMessage ?? (isOutdated
                    ? "La règle installée par une ancienne version est trop large. Reso ne l'utilise plus."
                    : "Facultatif. Tout programme de votre session pourra aussi changer adresses et DNS sans mot de passe."))
                    .font(.caption)
                    .foregroundStyle(privilegeVM.errorMessage == nil ? DashboardTheme.textSecondary : DashboardTheme.destructive)
            }

            Spacer()

            if privilegeVM.isWorking {
                ProgressView().controlSize(.small)
            } else {
                Button(isOutdated ? "Mettre à jour" : "Configurer") {
                    Task { await privilegeVM.install(includesProxy: false) }
                }
                .buttonStyle(DashboardPrimaryButtonStyle())
            }

            if !isOutdated {
                Button {
                    privilegeVM.dismissBanner()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ne plus proposer")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassCard(padding: 0, cornerRadius: 14)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

// MARK: - Preview

#Preview {
    MainView()
        .environmentObject(MainViewModel())
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
        .environmentObject(PrivilegeViewModel(quickAccess: .fixed(.notInstalled)))
        .environmentObject(ProfileStore(storage: .ephemeral()))
        .environmentObject(NetworkService())
        .frame(width: 960, height: 640)
}
