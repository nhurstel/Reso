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

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(profile.name) {
                if isActive { StatusLabel(.normal, String(localized: "Active")) }
            }
            HStack(spacing: 10) {
                ActionButton(String(localized: "Apply Profile"), isBusy: isBusy) { profileVM.applyProfile(profile) }
                    .buttonStyle(.prominent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(profileVM.isApplying && !isBusy)
                    .help("Apply this profile to the interface \(profile.interfaceDisplayName) (⌘↩)")

                Button("Edit Profile…") { profileVM.editProfile(profile) }
                    .buttonStyle(.framed)

                Menu {
                    ProfileSecondaryActions(profile: profile, onDelete: onDelete)
                } label: {
                    Text("More Actions  ▾")
                }
                .menuStyle(.button)
                .buttonStyle(.framed)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More actions")
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.bottom, 14)
        }
    }

    // MARK: - Settings

    private var ipv4: some View {
        DataSection(String(localized: "Address")) {
            DataRow(String(localized: "Interface"), "\(profile.interfaceDisplayName) (\(profile.interfaceName))", isData: false, isCopyable: false)
            DataRow(String(localized: "Mode"), profile.ipMode.label, isData: false, isCopyable: false)
            if profile.ipMode == .staticIP {
                DataRow(String(localized: "IP address"), profile.ipAddress)
                DataRow(String(localized: "Subnet mask"), profile.subnetDisplay)
                DataRow(
                    String(localized: "Gateway"), profile.gateway.isEmpty ? Measure.absent : profile.gateway,
                    isCopyable: !profile.gateway.isEmpty)
            }
        }
    }

    private var dns: some View {
        DataSection("DNS") {
            if profile.dnsServers.isEmpty {
                DataRow(String(localized: "DNS servers"), String(localized: "Automatic (DHCP)"), isData: false, isCopyable: false)
            }
            ForEach(Array(profile.dnsServers.enumerated()), id: \.offset) { index, server in
                DataRow(index == 0 ? String(localized: "Primary DNS") : String(localized: "Secondary DNS \(index)"), server)
            }
            if !profile.searchDomains.isEmpty {
                DataRow(String(localized: "Search domains"), profile.searchDomains.joined(separator: ", "))
            }
        }
    }

    private var ipv6: some View {
        DataSection("IPv6") {
            DataRow(String(localized: "Mode"), profile.ipv6Mode.label, isData: false, isCopyable: false)
            if profile.ipv6Mode == .manual {
                DataRow(String(localized: "IPv6 address"), profile.ipv6Address)
                DataRow(String(localized: "Prefix"), "/\(profile.ipv6PrefixLength)")
                if !profile.ipv6Gateway.isEmpty { DataRow(String(localized: "IPv6 gateway"), profile.ipv6Gateway) }
            }
        }
    }

    private var proxy: some View {
        DataSection(String(localized: "Proxy")) {
            if profile.proxy.hasHTTP {
                DataRow("HTTP", "\(profile.proxy.httpHost):\(profile.proxy.httpPort)")
            }
            if profile.proxy.hasHTTPS {
                DataRow("HTTPS", "\(profile.proxy.effectiveHTTPSHost):\(profile.proxy.effectiveHTTPSPort)")
            }
            if profile.proxy.hasSOCKS {
                DataRow("SOCKS", "\(profile.proxy.socksHost):\(profile.proxy.socksPort)")
            }
            if profile.proxy.hasPAC { DataRow(String(localized: "PAC URL"), profile.proxy.pacURL) }
            if profile.proxy.hasBypass { DataRow(String(localized: "Bypass"), profile.proxy.bypassDomains) }
        }
    }

    private var autoSwitch: some View {
        DataSection(String(localized: "Wi-Fi switching")) {
            DataRow("Wi-Fi", profile.autoSwitchSSIDs.joined(separator: ", "), isData: false)
            DataRow(String(localized: "Priority"), "\(profile.autoSwitchPriority)", isCopyable: false)
        }
    }

    private var information: some View {
        DataSection(String(localized: "Information")) {
            if !profile.groupName.isEmpty { DataRow(String(localized: "Group"), profile.groupName, isData: false, isCopyable: false) }
            if !profile.notes.isEmpty { DataRow(String(localized: "Notes"), profile.notes, isData: false) }
            DataRow(String(localized: "Created"), Measure.dayAndTime(profile.createdAt), isData: false, isCopyable: false)
            DataRow(String(localized: "Modified"), Measure.dayAndTime(profile.updatedAt), isData: false, isCopyable: false)
        }
    }
}

// MARK: - Preview

#Preview {
    ProfileDetailView(
        profile: NetworkProfile(name: "Office", interfaceName: "en0", interfaceDisplayName: "Wi-Fi"),
        onDelete: {})
        .environmentObject(ProfileStore(storage: .ephemeral()))
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
        .appSurface()
        .frame(width: 600, height: 700)
}
