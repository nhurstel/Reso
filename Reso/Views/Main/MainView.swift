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
        .alert("Reso", isPresented: $vm.showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(vm.alertMessage)
        }
        .overlay(alignment: .top) {
            if privilegeVM.showSudoersSetupBanner {
                SudoersSetupBanner()
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85), value: privilegeVM.showSudoersSetupBanner)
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
                    .foregroundStyle(DashboardTheme.accent)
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
                        .foregroundStyle(isSelected ? DashboardTheme.accent : DashboardTheme.textSecondary)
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
                banner(msg, color: DashboardTheme.destructive, icon: "xmark.circle.fill")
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
    private func banner(_ msg: String, color: Color, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(msg)
                .font(.callout)
                .foregroundStyle(DashboardTheme.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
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

// MARK: - Sudoers setup banner (glass)

struct SudoersSetupBanner: View {
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var privilegeVM: PrivilegeViewModel

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(DashboardTheme.warning.opacity(0.15))
                    .frame(width: 40, height: 40)
                Image(systemName: "lock.shield")
                    .font(.body)
                    .foregroundStyle(DashboardTheme.warning)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Configuration recommandée")
                    .font(.callout.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)
                Text("Ajoute Reso à sudoers pour exécuter networksetup sans invite de mot de passe à chaque profil.")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textSecondary)
            }

            Spacer()

            if privilegeVM.isSettingUpSudoers {
                ProgressView()
                    .scaleEffect(0.8)
            } else {
                Button("Configurer") {
                    privilegeVM.setupSudoers(
                        onSuccess: { profileVM.applySuccess = $0 },
                        onError: { profileVM.applyError = $0 }
                    )
                }
                .buttonStyle(DashboardPrimaryButtonStyle())
            }

            Button {
                privilegeVM.dismissSudoersSetup()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassCard(padding: 0, cornerRadius: 14)
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }
}

// MARK: - Preview

#Preview {
    MainView()
        .environmentObject(MainViewModel())
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(), historyStore: HistoryStore(), applier: NetworkApplier(), networkService: NetworkService()))
        .environmentObject(PrivilegeViewModel(applier: NetworkApplier()))
        .environmentObject(ProfileStore())
        .environmentObject(NetworkService())
        .frame(width: 960, height: 640)
}
