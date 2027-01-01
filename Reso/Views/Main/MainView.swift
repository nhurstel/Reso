import SwiftUI

// MARK: - MainView

struct MainView: View {
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var legacyRuleVM: LegacyRuleViewModel
    @EnvironmentObject var passwordVM: PasswordViewModel
    @AppStorage(AppSettings.hasSeenOnboardingKey) private var hasSeenOnboarding = false
    @AppStorage(AppSettings.debugConsoleEnabledKey) private var debugConsoleEnabled = false
    @State private var showOnboarding = false

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
            Rule(axis: .vertical).ignoresSafeArea()
            VStack(spacing: 0) {
                // In the layout, not overlaid: these notices stay until
                // an action and would hide the header buttons.
                // Sorted by severity: storage problem, then old authorization.
                StorageIssueBanner(store: vm.services.profileStore, title: String(localized: "Profiles"))
                StorageIssueBanner(store: vm.services.profileStore.groupStore, title: String(localized: "Groups"))
                StorageIssueBanner(store: vm.services.historyStore, title: String(localized: "History"))
                StorageIssueBanner(store: vm.services.wolStore, title: String(localized: "Saved devices"))
                if legacyRuleVM.isInstalled { LegacyRuleBanner() }
                if passwordVM.status == .outdated { RenewalBanner() }
                DetailContainer()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                FeedbackBanner()
                if debugConsoleEnabled {
                    Rule()
                    DebugConsoleView()
                }
            }
        }
        .frame(minWidth: 980, minHeight: 560)
        .appSurface()
        .sheet(isPresented: $profileVM.showProfileForm) {
            ProfileFormView(
                viewModel: ProfileFormViewModel(editing: profileVM.profileToEdit, group: profileVM.newProfileGroup),
                onSave: { profileVM.saveProfile($0) },
                onCancel: { profileVM.showProfileForm = false }
            )
        }
        .sheet(item: $profileVM.groupDraft) { GroupEditorView(draft: $0) }
        .modifier(ImportConfirmation())
        .modifier(ExportConfirmation())
        .task { await passwordVM.refresh() }
        .onAppear {
            if !hasSeenOnboarding { showOnboarding = true }
        }
        .sheet(isPresented: $showOnboarding) {
            WelcomeSheet()
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var networkService: NetworkService

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? Measure.absent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Reso").font(DashboardTheme.titleFont)
                Text("Network profiles for Mac")
                    .font(DashboardTheme.captionFont)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.top, 14)
            .accessibilityElement(children: .combine)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) {
                    ForEach(SidebarItem.groups, id: \.self) { group in
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(group, id: \.self) { item in
                                SidebarRow(item: item, isSelected: vm.selectedSidebarItem == item) {
                                    vm.selectedSidebarItem = item
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, DashboardTheme.sectionSpacing)
            }

            VStack(alignment: .leading, spacing: 10) {
                connectionStatus
                ActionButton(String(localized: "Refresh Interfaces"), isBusy: networkService.isRefreshing) {
                    networkService.refresh()
                }
                .buttonStyle(.compact)
                .help("Refresh the list of interfaces (⌘R)")
                Text("Version \(version)").caption()
            }
            .font(DashboardTheme.captionFont)
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.bottom, 14)
        }
        .frame(width: DashboardTheme.sidebarWidth, alignment: .leading)
    }

    private var connectionStatus: some View {
        let active = networkService.interfaces.filter(\.isActive).count
        let total = networkService.interfaces.count
        return StatusLabel(active > 0 ? .normal : .alert, String(localized: "Interfaces: \(active) of \(total)"))
            .accessibilityLabel("Active interfaces: \(active) of \(total)")
            .help("Active interfaces: \(active) of \(total)")
    }
}

private struct SidebarRow: View {
    let item: SidebarItem
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(item.title)
                // Bold is one point taller: without a fixed height, the selection shifts the list.
                .frame(height: 16)
                .modifier(RowStyle(isSelected: isSelected, isHovered: isHovered, hasRule: false))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(item.summary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Content

private struct DetailContainer: View {
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var networkService: NetworkService

    var body: some View {
        switch vm.selectedSidebarItem {
        case .interfaces:  InterfaceListView()
        case .profiles:    ProfileListView()
        case .comparison:  ProfileComparisonView()
        case .diagnostics: DiagnosticView(viewModel: DiagnosticViewModel())
        case .scanner:     LANScannerView(networkService: networkService, wolStore: vm.wolStore)
        case .monitoring:  MonitoringDashboardView()
        case .logs:        HistoryListView()
        }
    }
}

// MARK: - Result of an action

struct FeedbackBanner: View {
    @EnvironmentObject var profileVM: ProfileViewModel

    var body: some View {
        Group {
            if let message = profileVM.applySuccess {
                NoticeBar(level: .normal, title: message) {}
                    .padding(.bottom, DashboardTheme.rowInset)
            } else if let message = profileVM.applyError {
                NoticeBar(level: .critical, title: message) {
                    Button("Dismiss") { profileVM.dismissFeedback() }
                        .buttonStyle(.framed)
                        .keyboardShortcut(.cancelAction)
                }
                .padding(.bottom, DashboardTheme.rowInset)
            }
        }
        .onChange(of: profileVM.applySuccess) { Announcement.post($0 ?? "") }
        .onChange(of: profileVM.applyError) { Announcement.post($0 ?? "") }
    }
}

// MARK: - Import

/// Nothing is added before the user has seen the content of the file.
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
        VStack(alignment: .leading, spacing: DashboardTheme.paragraphSpacing) {
            Text("Import profiles").font(DashboardTheme.titleFont)
            Text("A profile determines the path of network traffic. Only import addresses you know.")
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                Rule()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        // A refused entry comes first: it needs checking.
                        ForEach(Array(preview.rejected.enumerated()), id: \.offset) { _, rejected in
                            entry(rejected.name, [rejected.reason], isRejected: true)
                        }
                        ForEach(preview.profiles) { profile in
                            entry(profile.name, ProfileImport.details(of: profile))
                        }
                    }
                }
                Rule()
            }

            Text("Wi-Fi switching is turned off on imported profiles.").caption()
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel Import", action: onCancel)
                    .buttonStyle(.framed)
                    .keyboardShortcut(.cancelAction)
                if !preview.profiles.isEmpty {
                    Button("Import Profiles", action: onImport)
                        .buttonStyle(.prominent)
                }
            }
        }
        .padding(DashboardTheme.margin)
        .frame(width: 520, height: 480)
        .appSurface()
    }

    private func entry(_ title: String, _ details: [String], isRejected: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if isRejected {
                StatusLabel(.alert, String(localized: "\(title): not imported")).padding(.leading, 3)
            } else {
                Text(title).bold()
            }
            ForEach(Array(details.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(DashboardTheme.captionFont)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rule() }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Export

/// Same warning for all exports: toolbar, menu and single profile.
private struct ExportConfirmation: ViewModifier {
    @EnvironmentObject var profileVM: ProfileViewModel

    private var isPresented: Binding<Bool> {
        Binding(get: { profileVM.pendingExport != nil }, set: { if !$0 { profileVM.pendingExport = nil } })
    }

    func body(content: Content) -> some View {
        content.alert("Export without encryption", isPresented: isPresented) {
            Button("Export Without Encryption") { profileVM.confirmExport() }
            Button("Cancel Export", role: .cancel) {}
        } message: {
            Text("Addresses, DNS servers, proxies and Wi-Fi network names will be readable in the file.")
        }
    }
}

// MARK: - Old authorization

/// The sudoers rule of earlier versions stays active until it is removed.
struct LegacyRuleBanner: View {
    @EnvironmentObject var legacyRuleVM: LegacyRuleViewModel

    var body: some View {
        NoticeBar(
            level: legacyRuleVM.errorMessage == nil ? .alert : .critical,
            title: String(localized: "Old authorization to remove"),
            message: legacyRuleVM.errorMessage
                ?? String(localized: "It bypasses the protection of macOS network settings. Reso no longer uses it.")
        ) {
            ActionButton(String(localized: "Remove Authorization"), isBusy: legacyRuleVM.isWorking) {
                Task { await legacyRuleVM.remove() }
            }
            .buttonStyle(.framed)
        }
    }
}

// MARK: - Authorization to renew

/// After an update, the service no longer obeys: it only recognizes the previous version.
struct RenewalBanner: View {
    @EnvironmentObject var passwordVM: PasswordViewModel

    var body: some View {
        NoticeBar(
            level: passwordVM.errorMessage == nil ? .alert : .critical,
            title: String(localized: "Authorization to renew"),
            message: passwordVM.errorMessage
                ?? String(localized: "It applies to another version of Reso, or to another account. Renew it to stop entering the administrator password.")
        ) {
            ActionButton(String(localized: "Renew Authorization"), isBusy: passwordVM.isWorking) {
                Task { await passwordVM.install() }
            }
            .buttonStyle(.framed)
        }
    }
}

// MARK: - Preview

#Preview {
    MainView()
        .environmentObject(MainViewModel())
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
        .environmentObject(LegacyRuleViewModel(rule: .absent))
        .environmentObject(PasswordViewModel(service: .fixed(.notInstalled)))
        .environmentObject(ProfileStore(storage: .ephemeral()))
        .environmentObject(NetworkService())
        .frame(width: 1000, height: 640)
}
