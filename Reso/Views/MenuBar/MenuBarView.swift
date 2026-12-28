import SwiftUI

// MARK: - MenuBarView
// Dropdown rapide depuis la menu bar

struct MenuBarView: View {
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var networkService: NetworkService
    @EnvironmentObject var profileStore: ProfileStore
    @EnvironmentObject var autoSwitchService: AutoSwitchService
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            MenuBarHeader()
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)

            Divider()

            if let lastProfile = autoSwitchService.lastAutoSwitchedProfileName {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.accentText)
                    Text(lastProfile)
                        .font(.callout)
                        .lineLimit(1)
                    Spacer()
                    if let date = autoSwitchService.lastAutoSwitchDate {
                        Text(date, style: .relative)
                            .font(.caption2)
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                Divider()
            }

            if !profileStore.profiles.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(profileVM.groupedProfiles) { entry in
                        Text(entry.group.isEmpty ? "PROFILS" : entry.group.uppercased())
                            .font(.caption2.bold())
                            .foregroundStyle(DashboardTheme.textTertiary)
                            .padding(.horizontal, 16)
                            .padding(.top, 10)

                        ForEach(entry.profiles) { profile in
                            MenuBarProfileRow(profile: profile)
                        }
                    }
                }
                .padding(.bottom, 8)

                Divider()
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("INTERFACES")
                    .font(.caption2.bold())
                    .foregroundStyle(DashboardTheme.textTertiary)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                ForEach(networkService.interfaces.filter { $0.isActive }) { iface in
                    MenuBarInterfaceRow(interface: iface)
                }

                if networkService.interfaces.filter({ $0.isActive }).isEmpty {
                    Text("Aucune interface active")
                        .font(.callout)
                        .foregroundStyle(DashboardTheme.textSecondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                }
            }
            .padding(.bottom, 8)

            Divider()

            VStack(spacing: 2) {
                MenuBarAction(title: "Ouvrir Reso", icon: "macwindow") {
                    openWindow(id: "main")
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
                .help("Ouvrir la fenêtre principale de Reso")
                MenuBarAction(title: "Vider le cache DNS", icon: "arrow.clockwise.icloud") {
                    profileVM.flushDNS()
                }
                .help("Purger le cache DNS local (dscacheutil -flushcache)")
                MenuBarAction(title: "Actualiser les interfaces", icon: "arrow.clockwise") {
                    networkService.refresh()
                }
                .help("Rafraîchir la liste des interfaces réseau")
                MenuBarAction(
                    title: autoSwitchService.isEnabled ? "AutoSwitch : Actif" : "AutoSwitch : Inactif",
                    icon: autoSwitchService.isEnabled ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath.circle"
                ) {
                    autoSwitchService.isEnabled.toggle()
                }
                Divider().padding(.horizontal, 8)
                MenuBarAction(title: "Quitter Reso", icon: "power") {
                    NSApplication.shared.terminate(nil)
                }
            }
            .padding(.vertical, 4)
        }
        .frame(width: 300)
    }
}

// MARK: - Header

struct MenuBarHeader: View {
    @EnvironmentObject var networkService: NetworkService
    @EnvironmentObject var monitoringService: MonitoringService

    var activeInterface: NetworkInterface? {
        networkService.primaryInterface
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: activeInterface?.type.icon ?? "network.slash")
                .font(.title2)
                .foregroundStyle(activeInterface != nil ? DashboardTheme.success : DashboardTheme.destructive)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(activeInterface?.displayName ?? "Non connecté")
                    .font(.headline)
                if let ip = activeInterface?.ipv4Address {
                    Text(ip)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(DashboardTheme.textSecondary)
                } else if let iface = activeInterface {
                    Text(iface.isActive ? "Actif" : "Inactif")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textSecondary)
                }
                if let ssid = activeInterface?.ssid {
                    Text(ssid)
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
                if monitoringService.isMonitoring {
                    MenuBarThroughputRow(
                        rxBps: monitoringService.currentThroughputIn,
                        txBps: monitoringService.currentThroughputOut
                    )
                }
            }

            Spacer()

            StatusDot(color: activeInterface != nil ? DashboardTheme.success : DashboardTheme.destructive, isActive: activeInterface != nil, animated: false)
        }
    }
}

// MARK: - Throughput row (affiché uniquement quand le monitoring est actif)

private struct MenuBarThroughputRow: View {
    let rxBps: Double
    let txBps: Double

    var body: some View {
        HStack(spacing: 8) {
            Label(formatBps(rxBps), systemImage: "arrow.down")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(DashboardTheme.chartBlue)
            Label(formatBps(txBps), systemImage: "arrow.up")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(DashboardTheme.accentText)
        }
        .labelStyle(.titleAndIcon)
    }

    private func formatBps(_ bps: Double) -> String {
        switch bps {
        case ..<1_000:          return String(format: "%.0f B/s", bps)
        case ..<1_000_000:      return String(format: "%.1f KB/s", bps / 1_000)
        default:                return String(format: "%.1f MB/s", bps / 1_000_000)
        }
    }
}

// MARK: - Profile row

struct MenuBarProfileRow: View {
    let profile: NetworkProfile
    @EnvironmentObject var profileVM: ProfileViewModel

    var body: some View {
        Button {
            profileVM.applyProfile(profile)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: profile.icon)
                    .frame(width: 16)
                    .foregroundStyle(profile.profileColor.color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(profile.name)
                        .font(.callout)
                    Text(profile.summary)
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.textSecondary)
                }
                Spacer()
                if profile.isDefault {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.brandPeach)
                }
                Image(systemName: "bolt")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .background(Color.clear)
        .hoverEffect()
    }
}

// MARK: - Interface row

struct MenuBarInterfaceRow: View {
    let interface: NetworkInterface

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: interface.type.icon)
                .frame(width: 16)
                .foregroundStyle(DashboardTheme.textSecondary)
            Text(interface.displayName)
                .font(.callout)
            Spacer()
            Text(interface.ipDisplay)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(DashboardTheme.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
    }
}

// MARK: - Action button

struct MenuBarAction: View {
    let title: String
    let icon: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .frame(width: 16)
                    .foregroundStyle(DashboardTheme.textSecondary)
                Text(title)
                    .font(.callout)
                Spacer()
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(isHovered ? Color.secondary.opacity(0.15) : Color.clear)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// Hover effect helper
extension View {
    func hoverEffect() -> some View {
        modifier(HoverEffectModifier())
    }
}

struct HoverEffectModifier: ViewModifier {
    @State private var hovered = false
    func body(content: Content) -> some View {
        content
            .background(hovered ? Color.secondary.opacity(0.12) : Color.clear)
            .onHover { hovered = $0 }
    }
}

// MARK: - Preview

#Preview {
    let ns = NetworkService()
    let ps = ProfileStore(storage: .ephemeral())
    return MenuBarView()
        .environmentObject(ProfileViewModel(profileStore: ps, historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: ns))
        .environmentObject(ns)
        .environmentObject(ps)
        .environmentObject(AutoSwitchService(networkService: ns, profileStore: ps))
        .environmentObject(MonitoringService())
}
