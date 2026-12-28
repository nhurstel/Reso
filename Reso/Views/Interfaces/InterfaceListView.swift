import SwiftUI

// MARK: - InterfaceListView

struct InterfaceListView: View {
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var networkService: NetworkService
    @State private var showInactiveInterfaces = true

    /// Interfaces triées : actives en premier, puis inactives
    private var sortedInterfaces: [NetworkInterface] {
        let active = networkService.interfaces.filter(\.isActive)
        let inactive = networkService.interfaces.filter { !$0.isActive }
        if showInactiveInterfaces {
            return active + inactive
        }
        return active
    }

    var body: some View {
        HStack(spacing: 0) {
            interfaceSidebar
            DashboardDivider(vertical: true)

            if let iface = vm.selectedInterface {
                InterfaceDetailView(interface: iface)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(iface.id)
                    .transition(.opacity)
            } else {
                PlaceholderView(
                    title: "Aucune interface sélectionnée",
                    icon: "network",
                    description: "Sélectionner une interface dans la liste pour afficher ses détails."
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(DashboardTheme.background)
    }

    // MARK: - Sidebar

    private var interfaceSidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Interfaces réseau")
                    .font(.title3.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)
                Spacer()

                if networkService.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .tint(DashboardTheme.accent)
                }

                Button {
                    showInactiveInterfaces.toggle()
                } label: {
                    Image(systemName: showInactiveInterfaces ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        .font(.system(size: 14))
                }
                .buttonStyle(.plain)
                .foregroundStyle(showInactiveInterfaces ? DashboardTheme.textSecondary : DashboardTheme.accentText)
                .help(showInactiveInterfaces ? "Masquer les interfaces inactives" : "Afficher toutes les interfaces")

                Button {
                    profileVM.snapshotCurrentInterface(vm.selectedInterface)
                    vm.selectedSidebarItem = .profiles
                } label: {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .foregroundStyle(DashboardTheme.textSecondary)
                .disabled(vm.selectedInterface == nil)
                .help("Capturer la configuration de l’interface sélectionnée dans un nouveau profil")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            DashboardDivider()

            ScrollView {
                VStack(spacing: 2) {
                    let active = sortedInterfaces.filter(\.isActive)
                    let inactive = sortedInterfaces.filter { !$0.isActive }

                    if !active.isEmpty {
                        SectionHeader("Actives")
                        ForEach(active) { iface in
                            interfaceRow(iface)
                        }
                    }

                    if !inactive.isEmpty && showInactiveInterfaces {
                        SectionHeader("Inactives")
                        ForEach(inactive) { iface in
                            interfaceRow(iface)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .frame(width: 300)
        .background(DashboardTheme.surfaceBase)
    }

    private func interfaceRow(_ iface: NetworkInterface) -> some View {
        let isSelected = vm.selectedInterface?.id == iface.id
        return Button {
            withAnimation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
                vm.selectedInterface = iface
            }
        } label: {
            InterfaceRowView(interface: iface, isSelected: isSelected)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Interface row

struct InterfaceRowView: View {
    let interface: NetworkInterface
    var isSelected: Bool = false
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(interface.isActive ? DashboardTheme.success.opacity(0.15) : DashboardTheme.surfaceLight)
                    .frame(width: 36, height: 36)
                Image(systemName: interface.type.icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(interface.isActive ? DashboardTheme.success : DashboardTheme.textTertiary)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(interface.displayName)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(DashboardTheme.textPrimary)
                    if let ssid = interface.ssid {
                        PillBadge(text: ssid, color: DashboardTheme.accent)
                    }
                }
                HStack(spacing: 4) {
                    MonoText(text: interface.bsdName, color: DashboardTheme.textTertiary, size: 10)
                    if interface.isActive {
                        Text("·")
                            .font(.caption2)
                            .foregroundStyle(DashboardTheme.textTertiary)
                        MonoText(text: interface.ipDisplay, color: DashboardTheme.textSecondary, size: 11)
                    } else {
                        Text("· Inactif")
                            .font(.caption2)
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                }
            }

            Spacer()

            StatusDot(color: interface.isActive ? DashboardTheme.success : DashboardTheme.textTertiary, isActive: interface.isActive, accessibilityLabel: interface.isActive ? "Interface active" : "Interface inactive")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isSelected ? DashboardTheme.accentDim : (isHovered ? DashboardTheme.hoverFill : .clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isSelected ? DashboardTheme.accent.opacity(0.3) : .clear, lineWidth: 0.5)
        )
        .padding(.horizontal, 8)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Preview

#Preview {
    InterfaceListView()
        .environmentObject(MainViewModel())
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
        .environmentObject(NetworkService())
        .frame(width: 800, height: 500)
}
