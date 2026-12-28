import SwiftUI

// MARK: - InterfaceDetailView

struct InterfaceDetailView: View {
    let interface: NetworkInterface
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var profileStore: ProfileStore

    @State private var confirmsDHCP = false

    private var usesManualAddress: Bool { interface.ipv4Method == .manual }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Header card
                InterfaceHeaderView(interface: interface)
                    .glassCard(padding: 20, cornerRadius: 20)
                    .padding(.horizontal, DashboardTheme.contentPadding)

                // IP Config
                DetailSection(title: "Configuration IPv4") {
                    DetailRow(label: "Adresse IP", value: interface.ipv4Address ?? "—", mono: true)
                    DetailRow(label: "Masque", value: interface.subnetDisplay, mono: true)
                    DetailRow(label: "Passerelle", value: interface.gateway ?? "—", mono: true)
                }

                // DNS
                DetailSection(title: "DNS") {
                    if interface.dns.isEmpty {
                        DetailRow(label: "Serveurs", value: "—")
                    } else {
                        ForEach(Array(interface.dns.enumerated()), id: \.offset) { idx, server in
                            DetailRow(label: idx == 0 ? "Primaire" : "Secondaire \(idx)", value: server, mono: true)
                        }
                    }
                }

                // Wi-Fi
                if interface.type == .wifi {
                    DetailSection(title: "Wi-Fi") {
                        DetailRow(label: "SSID", value: interface.ssid ?? "—")
                    }
                }

                // Matériel
                DetailSection(title: "Matériel") {
                    DetailRow(label: "BSD Name", value: interface.bsdName, mono: true)
                    DetailRow(label: "Adresse MAC", value: interface.macAddress ?? "—", mono: true)
                    DetailRow(label: "Type", value: interface.type.rawValue)
                    if let ipv6 = interface.ipv6Address {
                        DetailRow(label: "IPv6", value: ipv6, mono: true)
                    }
                }

                // Profils associés
                let relatedProfiles = profileStore.profilesForInterface(interface.bsdName)
                if !relatedProfiles.isEmpty {
                    DetailSection(title: "Profils associés (\(relatedProfiles.count))") {
                        ForEach(relatedProfiles) { profile in
                            Button {
                                vm.selectedSidebarItem = .profiles
                                profileVM.selectedProfile = profile
                            } label: {
                                HStack {
                                    Image(systemName: "rectangle.stack")
                                        .foregroundStyle(profile.profileColor.color)
                                    Text(profile.name)
                                        .foregroundStyle(DashboardTheme.textPrimary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(DashboardTheme.textTertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, 2)
                        }
                    }
                }

                // Actions
                HStack(spacing: 12) {
                    if interface.isActive {
                        Button {
                            if usesManualAddress { confirmsDHCP = true } else { profileVM.renewDHCP(interface: interface) }
                        } label: {
                            Label(usesManualAddress ? "Passer en DHCP…" : "Renouveler DHCP", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(DashboardSecondaryButtonStyle())
                        .help(usesManualAddress
                            ? "Remplacer l'adresse fixe par une adresse automatique"
                            : "Forcer le renouvellement du bail DHCP sur cette interface")
                        .confirmationDialog("Passer \(interface.displayName) en DHCP ?", isPresented: $confirmsDHCP) {
                            Button("Passer en DHCP", role: .destructive) { profileVM.renewDHCP(interface: interface) }
                            Button("Annuler", role: .cancel) {}
                        } message: {
                            Text("L'adresse fixe \(interface.ipDisplay) sera remplacée. Créez un snapshot avant si vous voulez la retrouver.")
                        }
                        .disabled(profileVM.isApplying)
                    }

                    Button {
                        profileVM.snapshotCurrentInterface(interface)
                        vm.selectedSidebarItem = .profiles
                    } label: {
                        Label("Snapshot", systemImage: "camera")
                    }
                    .buttonStyle(DashboardSecondaryButtonStyle())
                    .help("Capturer la configuration actuelle de cette interface en profil")

                    Button {
                        profileVM.profileToEdit = nil
                        profileVM.showProfileForm = true
                    } label: {
                        Label("Nouveau profil", systemImage: "plus")
                    }
                    .buttonStyle(DashboardPrimaryButtonStyle())
                    .help("Créer un nouveau profil réseau vierge")
                }
                .padding(.horizontal, DashboardTheme.contentPadding)
            }
            .padding(.vertical, DashboardTheme.contentPadding)
        }
        .background(DashboardTheme.background)
    }
}

// MARK: - Header (glass card)

struct InterfaceHeaderView: View {
    let interface: NetworkInterface

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(interface.isActive ? DashboardTheme.success.opacity(0.12) : DashboardTheme.hoverFill)
                    .frame(width: 56, height: 56)
                Image(systemName: interface.type.icon)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(interface.isActive ? DashboardTheme.success : DashboardTheme.textTertiary)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(interface.displayName)
                    .font(.title3.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)
                if let ssid = interface.ssid {
                    PillBadge(text: ssid, color: DashboardTheme.accent)
                }
                HStack(spacing: 6) {
                    StatusDot(color: interface.isActive ? DashboardTheme.success : DashboardTheme.textTertiary, isActive: interface.isActive, size: 6)
                    Text(interface.isActive ? "Actif" : "Inactif")
                        .font(.caption)
                        .foregroundStyle(interface.isActive ? DashboardTheme.success : DashboardTheme.textTertiary)
                }
            }

            Spacer()

            if interface.isActive, let ip = interface.ipv4Address {
                MonoText(text: ip, color: DashboardTheme.accent, size: 14)
            }
        }
    }
}

// MARK: - Reusable detail components (glass cards)

struct DetailSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(DashboardTheme.accent.opacity(0.5))
                    .frame(width: 2, height: 10)
                Text(title.uppercased())
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
            .padding(.horizontal, DashboardTheme.contentPadding)

            VStack(spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(padding: 0)
            .padding(.horizontal, DashboardTheme.contentPadding)
        }
    }
}

struct DetailRow: View {
    let label: String
    let value: String
    var mono: Bool = false
    var copyable: Bool = true

    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(label)
                    .font(.callout)
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .frame(width: 130, alignment: .leading)

                if mono && value != "—" {
                    MonoText(text: value)
                } else {
                    Text(value)
                        .textSelection(.enabled)
                        .foregroundStyle(value == "—" ? DashboardTheme.textTertiary : DashboardTheme.textPrimary)
                }

                Spacer()

                if copyable && value != "—" {
                    Button {
                        value.copyToPasteboard()
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .foregroundStyle(copied ? DashboardTheme.accentText : DashboardTheme.textTertiary)
                            .font(.caption)
                            .modifier(SymbolReplaceTransitionModifier())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            DashboardDivider()
                .padding(.leading, 16)
        }
    }
}

// MARK: - Preview

#Preview {
    InterfaceDetailView(interface: .mockWifi)
        .environmentObject(MainViewModel())
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
        .environmentObject(ProfileStore(storage: .ephemeral()))
        .frame(width: 600, height: 700)
}
