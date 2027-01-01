import SwiftUI

// MARK: - MenuBarView
// Menu bar panel: state, profile switching, common actions.

struct MenuBarView: View {
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var networkService: NetworkService
    @EnvironmentObject var profileStore: ProfileStore
    @EnvironmentObject var autoSwitchService: AutoSwitchService
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuBarConnection()
            Rule()
            feedback
            if !profileStore.profiles.isEmpty {
                profiles
                Rule()
            }
            autoSwitch
            Rule()
            actions
        }
        .frame(width: 320)
        .appSurface()
    }

    // MARK: - Result

    /// The main window may be closed: the result appears here too.
    @ViewBuilder
    private var feedback: some View {
        if let message = profileVM.applyError {
            NoticeBar(level: .critical, title: message) {}
        } else if let message = profileVM.applySuccess {
            NoticeBar(level: .normal, title: message) {}
        }
    }

    // MARK: - Profiles

    private var profiles: some View {
        section(String(localized: "Apply a profile")) {
            let groups = profileVM.groupedProfiles.filter { !$0.profiles.isEmpty }
            ForEach(groups) { group in
                if groups.count > 1 {
                    Text(group.group.isEmpty ? "No group" : group.group)
                        .caption()
                        .padding(.horizontal, DashboardTheme.margin)
                        .padding(.top, 6)
                }
                ForEach(group.profiles) { profile in
                    MenuBarProfileRow(
                        profile: profile,
                        isActive: profileVM.activeProfileIDs.contains(profile.id),
                        operation: profileVM.operation
                    ) { profileVM.applyProfile(profile) }
                }
            }
        }
    }

    // MARK: - Wi-Fi switching

    private var autoSwitch: some View {
        Toggle(isOn: $autoSwitchService.isEnabled) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Switch profile based on Wi-Fi")
                if let name = autoSwitchService.lastAutoSwitchedProfileName,
                   let date = autoSwitchService.lastAutoSwitchDate {
                    Text("Last switch: \(name), \(Measure.dayAndTime(date))")
                        .caption()
                        .lineLimit(2)
                }
            }
        }
        .toggleStyle(.square)
        .padding(.horizontal, DashboardTheme.margin)
        .padding(.vertical, 10)
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(spacing: 0) {
            MenuBarRow(action: {
                openWindow(id: "main")
                NSApplication.shared.activate(ignoringOtherApps: true)
            }) { Text("Open Reso") }
            MenuBarRow(isBusy: networkService.isRefreshing, action: networkService.refresh) {
                Text("Refresh Interfaces")
            }
            MenuBarRow(isBusy: profileVM.operation == .flushDNS, action: profileVM.flushDNS) {
                Text("Flush DNS Cache")
            }
            .disabled(profileVM.isApplying && profileVM.operation != .flushDNS)
            MenuBarRow(action: { NSApplication.shared.terminate(nil) }) { Text("Quit Reso") }
        }
        .padding(.vertical, 6)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title)
                .padding(.horizontal, DashboardTheme.margin)
                .padding(.top, 10)
                .padding(.bottom, 4)
            content()
        }
        .padding(.bottom, 8)
    }
}

// MARK: - Connection

private struct MenuBarConnection: View {
    @EnvironmentObject var networkService: NetworkService
    @EnvironmentObject var monitoringService: MonitoringService

    private var active: [NetworkInterface] {
        networkService.interfaces.filter { $0.isActive && $0.type != .loopback }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let date = monitoringService.lostSince { ConnectionLostBanner(lastReception: date) }
            VStack(alignment: .leading, spacing: 12) {
                if active.isEmpty { StatusLabel(.alert, String(localized: "No active interface")) }
                ForEach(active, content: row)
                if monitoringService.isMonitoring, monitoringService.lostSince == nil,
                   let sample = monitoringService.samples.last {
                    HStack(spacing: DashboardTheme.linkSpacing) {
                        Text("In: \(MonitoringSample.formatThroughput(sample.throughputIn))")
                        Text("Out: \(MonitoringSample.formatThroughput(sample.throughputOut))")
                    }
                    .font(DashboardTheme.captionFont)
                    .monospacedDigit()
                }
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.vertical, 12)
        }
    }

    private func row(_ interface: NetworkInterface) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(interface.displayName).bold()
                Spacer(minLength: 8)
                if let ssid = interface.ssid { Text(ssid).caption() }
            }
            .lineLimit(1)
            HStack(alignment: .firstTextBaseline) {
                MonoText(interface.ipDisplay)
                Spacer(minLength: 8)
                if let address = interface.ipv4Address {
                    Button("Copy Address") { address.copyToPasteboard() }
                        .buttonStyle(.compact)
                        .accessibilityLabel("Copy the address of \(interface.displayName)")
                }
            }
        }
    }
}

// MARK: - Rows

/// Action over the full width of the panel. The tick marks show the action in progress.
private struct MenuBarRow<Content: View>: View {
    var isBusy = false
    let action: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button {
            if !isBusy { action() }
        } label: {
            HStack(spacing: 8) {
                content
                if isBusy {
                    Spacer(minLength: 0)
                    BusyGraduations()
                }
            }
            .modifier(RowStyle(isHovered: isHovered && isEnabled && !isBusy, hasRule: false))
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : DashboardTheme.disabledOpacity)
        .onHover { isHovered = $0 }
        .accessibilityValue(isBusy ? "In progress" : "")
    }
}

private struct MenuBarProfileRow: View {
    let profile: NetworkProfile
    let isActive: Bool
    let operation: ProfileViewModel.Operation?
    let onApply: () -> Void

    private var isBusy: Bool { operation == .apply(profile.id) }

    var body: some View {
        MenuBarRow(isBusy: isBusy, action: onApply) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                ProfileIcon(icon: profile.icon, color: profile.profileColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name).lineLimit(1)
                    Text("\(profile.ipMode == .staticIP ? profile.ipAddress : "DHCP"), \(profile.interfaceDisplayName)")
                        .caption()
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if isActive && !isBusy { StatusLabel(.normal, String(localized: "Active")) }
            }
        }
        .disabled(operation != nil && !isBusy)
        .accessibilityLabel("Apply the profile \(profile.name)")
        .accessibilityValue(isBusy ? "In progress" : isActive ? "Active" : "Inactive")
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
