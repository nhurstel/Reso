import SwiftUI

// MARK: - InterfaceListView

struct InterfaceListView: View {
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var networkService: NetworkService
    @State private var showsInactive = true
    @FocusState private var isListFocused: Bool

    private var active: [NetworkInterface] { networkService.interfaces.filter(\.isActive) }
    private var inactive: [NetworkInterface] {
        showsInactive ? networkService.interfaces.filter { !$0.isActive } : []
    }

    /// In display order.
    private var interfaces: [NetworkInterface] { active + inactive }

    private var displayed: NetworkInterface? {
        vm.selectedInterface ?? networkService.suggestedInterface ?? interfaces.first
    }

    var body: some View {
        HStack(spacing: 0) {
            list.frame(width: DashboardTheme.listWidth)
            Rule(axis: .vertical)
            Group {
                if let interface = displayed {
                    InterfaceDetailView(interface: interface).id(interface.id)
                } else {
                    EmptyState(
                        message: String(localized: "No interface detected"),
                        detail: String(localized: "Connect a network adapter, then refresh the interfaces."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            PageHeader(String(localized: "Interfaces"))
            Toggle("Show inactive interfaces", isOn: $showsInactive)
                .toggleStyle(.square)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DashboardTheme.margin)
                .padding(.bottom, 12)
            Rule()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    section(String(localized: "Active interfaces"), active)
                    section(String(localized: "Inactive interfaces"), inactive)
                }
                .padding(.bottom, DashboardTheme.margin)
            }
            .arrowSelection(isFocused: $isListFocused) { offset in
                let next = interfaces.map(\.bsdName).neighbor(of: displayed?.bsdName, offset: offset)
                vm.selectedInterface = interfaces.first { $0.bsdName == next }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ interfaces: [NetworkInterface]) -> some View {
        if !interfaces.isEmpty {
            ListSectionTitle(title: title, count: interfaces.count)
                .padding(.horizontal, DashboardTheme.margin)
                .padding(.top, 18)
                .padding(.bottom, 6)
            ForEach(interfaces) { interface in
                Button { select(interface) } label: { InterfaceRow(interface: interface) }
                    .buttonStyle(RowButtonStyle(
                        isSelected: displayed?.bsdName == interface.bsdName, hasRule: false))
            }
        }
    }

    private func select(_ interface: NetworkInterface) {
        vm.selectedInterface = interface
        isListFocused = true
    }
}

// MARK: - Row

/// The section already tells whether the interface is active: the row does not repeat it.
private struct InterfaceRow: View {
    let interface: NetworkInterface

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(interface.displayName)
            if interface.isActive {
                Text(interface.ipDisplay)
                    .font(DashboardTheme.dataFont)
                    .foregroundStyle(DashboardTheme.secondary)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(interface.isActive
            ? "\(interface.displayName), active, \(interface.ipv4Address ?? String(localized: "no IPv4 address"))"
            : "\(interface.displayName), inactive")
    }
}

// MARK: - Preview

#Preview {
    InterfaceListView()
        .environmentObject(MainViewModel())
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
        .environmentObject(ProfileStore(storage: .ephemeral()))
        .environmentObject(NetworkService())
        .appSurface()
        .frame(width: 800, height: 500)
}
