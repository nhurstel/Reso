import SwiftUI

// MARK: - ProfileDetailView

struct ProfileDetailView: View {
    let profile: NetworkProfile
    let onDelete: () -> Void
    @EnvironmentObject var profileVM: ProfileViewModel

    private var isActive: Bool { profileVM.activeProfileIDs.contains(profile.id) }
    private var isBusy: Bool { profileVM.operation == .apply(profile.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rule()
            ScrollView {
                VStack(alignment: .leading, spacing: DashboardTheme.margin) {
                    ipv4
                    dns
                    if profile.ipv6Mode != .automatic { ipv6 }
                    if profile.proxy.isEnabled { proxy }
                    if profile.isAutoSwitchEnabled && !profile.autoSwitchSSIDs.isEmpty { autoSwitch }
                    information
                }
                .padding(DashboardTheme.margin)
            }
        }
    }

    // MARK: - En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(profile.name) {
                if isActive { StatusLabel(.normal, "Actif") }
            }
            HStack(spacing: 10) {
                ActionButton("Appliquer le profil", isBusy: isBusy) { profileVM.applyProfile(profile) }
                    .buttonStyle(.prominent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(profileVM.isApplying && !isBusy)
                    .help("Appliquer ce profil à l’interface \(profile.interfaceDisplayName) (⌘↩)")

                Button("Modifier le profil…") { profileVM.editProfile(profile) }
                    .buttonStyle(.framed)

                Menu {
                    ProfileSecondaryActions(profile: profile, onDelete: onDelete)
                } label: {
                    Text("Autres actions  ▾")
                }
                .menuStyle(.button)
                .buttonStyle(.framed)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Autres actions")
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.bottom, 14)
        }
    }

    // MARK: - Réglages

    private var ipv4: some View {
        DataSection("Adresse") {
            DataRow("Interface", "\(profile.interfaceDisplayName) (\(profile.interfaceName))", isData: false, isCopyable: false)
            DataRow("Mode", profile.ipMode.rawValue, isData: false, isCopyable: false)
            if profile.ipMode == .staticIP {
                DataRow("Adresse IP", profile.ipAddress)
                DataRow("Masque", profile.subnetDisplay)
                DataRow(
                    "Passerelle", profile.gateway.isEmpty ? Measure.absent : profile.gateway,
                    isCopyable: !profile.gateway.isEmpty)
            }
        }
    }

    private var dns: some View {
        DataSection("DNS") {
            if profile.dnsServers.isEmpty {
                DataRow("Serveurs DNS", "Automatique (DHCP)", isData: false, isCopyable: false)
            }
            ForEach(Array(profile.dnsServers.enumerated()), id: \.offset) { index, server in
                DataRow(index == 0 ? "DNS primaire" : "DNS secondaire \(index)", server)
            }
            if !profile.searchDomains.isEmpty {
                DataRow("Domaines de recherche", profile.searchDomains.joined(separator: ", "))
            }
        }
    }

    private var ipv6: some View {
        DataSection("IPv6") {
            DataRow("Mode", profile.ipv6Mode.rawValue, isData: false, isCopyable: false)
            if profile.ipv6Mode == .manual {
                DataRow("Adresse IPv6", profile.ipv6Address)
                DataRow("Préfixe", "/\(profile.ipv6PrefixLength)")
            }
        }
    }

    private var proxy: some View {
        DataSection("Proxy") {
            if profile.proxy.hasHTTP {
                DataRow("HTTP", "\(profile.proxy.httpHost):\(profile.proxy.httpPort)")
            }
            if profile.proxy.hasHTTPS {
                DataRow("HTTPS", "\(profile.proxy.effectiveHTTPSHost):\(profile.proxy.effectiveHTTPSPort)")
            }
            if profile.proxy.hasSOCKS {
                DataRow("SOCKS", "\(profile.proxy.socksHost):\(profile.proxy.socksPort)")
            }
            if profile.proxy.hasPAC { DataRow("URL PAC", profile.proxy.pacURL) }
            if profile.proxy.hasBypass { DataRow("Contournement", profile.proxy.bypassDomains) }
        }
    }

    private var autoSwitch: some View {
        DataSection("Application automatique") {
            DataRow("Réseaux Wi-Fi (SSID)", profile.autoSwitchSSIDs.joined(separator: ", "), isData: false)
            DataRow("Priorité", "\(profile.autoSwitchPriority)", isCopyable: false)
        }
    }

    private var information: some View {
        DataSection("Informations") {
            if !profile.groupName.isEmpty { DataRow("Groupe", profile.groupName, isData: false, isCopyable: false) }
            if !profile.notes.isEmpty { DataRow("Notes", profile.notes, isData: false) }
            DataRow("Création", Measure.dayAndTime(profile.createdAt), isData: false, isCopyable: false)
            DataRow("Modification", Measure.dayAndTime(profile.updatedAt), isData: false, isCopyable: false)
        }
    }
}

// MARK: - Preview

#Preview {
    ProfileDetailView(
        profile: NetworkProfile(name: "Bureau", interfaceName: "en0", interfaceDisplayName: "Wi-Fi"),
        onDelete: {})
        .environmentObject(ProfileStore(storage: .ephemeral()))
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
        .appSurface()
        .frame(width: 600, height: 700)
}
