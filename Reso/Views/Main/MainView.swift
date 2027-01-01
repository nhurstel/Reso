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
                // Dans la mise en page, pas en surimpression : ces bandeaux restent affichés
                // jusqu'à une action et masqueraient les boutons d'en-tête.
                // Triés par gravité : défaut d'enregistrement, puis ancienne autorisation.
                StorageIssueBanner(store: vm.services.profileStore, title: "Profils")
                StorageIssueBanner(store: vm.services.profileStore.groupStore, title: "Groupes")
                StorageIssueBanner(store: vm.services.historyStore, title: "Historique")
                StorageIssueBanner(store: vm.services.wolStore, title: "Équipements enregistrés")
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

// MARK: - Barre latérale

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
                Text("Gestion des profils réseau sur Mac")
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
                ActionButton("Actualiser les interfaces", isBusy: networkService.isRefreshing) {
                    networkService.refresh()
                }
                .buttonStyle(.compact)
                .help("Actualiser la liste des interfaces (⌘R)")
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
        return StatusLabel(active > 0 ? .normal : .alert, "Interfaces : \(active) sur \(total)")
            .accessibilityLabel("Interfaces actives : \(active) sur \(total)")
            .help("Interfaces actives : \(active) sur \(total)")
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
                // Le gras est plus haut d’un point : sans hauteur fixe, la sélection décale la liste.
                .frame(height: 16)
                .modifier(RowStyle(isSelected: isSelected, isHovered: isHovered, hasRule: false))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(item.summary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Contenu

private struct DetailContainer: View {
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var networkService: NetworkService

    var body: some View {
        switch vm.selectedSidebarItem {
        case .interfaces:  InterfaceListView()
        case .profiles:    ProfileListView()
        case .comparison:  ProfileComparisonView()
        case .diagnostics: DiagnosticView(viewModel: DiagnosticViewModel())
        case .scanner:
            LANScannerView(viewModel: LANScannerViewModel(networkService: networkService, wolStore: vm.wolStore))
        case .monitoring:  MonitoringDashboardView()
        case .logs:        HistoryListView()
        }
    }
}

// MARK: - Résultat d'une action

struct FeedbackBanner: View {
    @EnvironmentObject var profileVM: ProfileViewModel

    var body: some View {
        Group {
            if let message = profileVM.applySuccess {
                NoticeBar(level: .normal, title: message) {}
                    .padding(.bottom, DashboardTheme.rowInset)
            } else if let message = profileVM.applyError {
                NoticeBar(level: .critical, title: message) {
                    Button("Fermer le message") { profileVM.dismissFeedback() }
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
        VStack(alignment: .leading, spacing: DashboardTheme.paragraphSpacing) {
            Text("Import de profils").font(DashboardTheme.titleFont)
            Text("Un profil détermine le chemin du trafic réseau. N’importer que des adresses connues.")
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                Rule()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        // Une entrée refusée passe en premier : elle demande une vérification.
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

            Text("Le changement de profil par Wi-Fi est désactivé sur les profils importés.").caption()
            HStack(spacing: 10) {
                Spacer()
                Button("Annuler l’import", action: onCancel)
                    .buttonStyle(.framed)
                    .keyboardShortcut(.cancelAction)
                if !preview.profiles.isEmpty {
                    Button("Importer les profils", action: onImport)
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
                StatusLabel(.alert, "\(title) : non importé").padding(.leading, 3)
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

/// Même avertissement pour tous les exports : barre d'outils, menu et profil seul.
private struct ExportConfirmation: ViewModifier {
    @EnvironmentObject var profileVM: ProfileViewModel

    private var isPresented: Binding<Bool> {
        Binding(get: { profileVM.pendingExport != nil }, set: { if !$0 { profileVM.pendingExport = nil } })
    }

    func body(content: Content) -> some View {
        content.alert("Export sans chiffrement", isPresented: isPresented) {
            Button("Exporter sans chiffrement") { profileVM.confirmExport() }
            Button("Annuler l’export", role: .cancel) {}
        } message: {
            Text("Les adresses, les serveurs DNS, les proxys et les noms de réseau Wi-Fi seront lisibles dans le fichier.")
        }
    }
}

// MARK: - Ancienne autorisation

/// La règle sudoers des versions précédentes reste active tant qu'elle n'est pas supprimée.
struct LegacyRuleBanner: View {
    @EnvironmentObject var legacyRuleVM: LegacyRuleViewModel

    var body: some View {
        NoticeBar(
            level: legacyRuleVM.errorMessage == nil ? .alert : .critical,
            title: "Ancienne autorisation à supprimer",
            message: legacyRuleVM.errorMessage
                ?? "Elle contourne la protection des réglages réseau de macOS. Reso ne l’utilise plus."
        ) {
            ActionButton("Supprimer l’autorisation", isBusy: legacyRuleVM.isWorking) {
                Task { await legacyRuleVM.remove() }
            }
            .buttonStyle(.framed)
        }
    }
}

// MARK: - Autorisation à renouveler

/// Après une mise à jour, le service n'obéit plus : il ne reconnaît que l'ancienne version.
struct RenewalBanner: View {
    @EnvironmentObject var passwordVM: PasswordViewModel

    var body: some View {
        NoticeBar(
            level: passwordVM.errorMessage == nil ? .alert : .critical,
            title: "Autorisation à renouveler",
            message: passwordVM.errorMessage
                ?? "Elle vaut pour une autre version de Reso, ou un autre compte. Renouveler pour ne plus saisir le mot de passe administrateur."
        ) {
            ActionButton("Renouveler l’autorisation", isBusy: passwordVM.isWorking) {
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
