import SwiftUI

// MARK: - ProfileFormView
// Creating and editing a profile.

struct ProfileFormView: View {
    /// @StateObject: the sheet is rebuilt at each network refresh,
    /// an object recreated at that time would erase the entry.
    @StateObject private var viewModel: ProfileFormViewModel
    private let onSave: (NetworkProfile) -> Void
    private let onCancel: () -> Void

    @EnvironmentObject var networkService: NetworkService
    @EnvironmentObject var profileStore: ProfileStore
    @FocusState private var isNotesFocused: Bool

    init(
        viewModel: @autoclosure @escaping () -> ProfileFormViewModel,
        onSave: @escaping (NetworkProfile) -> Void,
        onCancel: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(viewModel.existingId == nil ? String(localized: "New profile") : String(localized: "Edit profile"))
            Rule()
            ScrollView {
                VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) {
                    identity
                    ipv4
                    dns
                    ipv6
                    proxy
                    autoSwitch
                    notes
                }
                .padding(DashboardTheme.margin)
            }
            Rule()
            footer
        }
        .frame(width: 600, height: 600)
        .appSurface()
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            // An empty field is not an error: the list shows what remains to be entered.
            if !viewModel.problems.isEmpty {
                Text("To complete: \(viewModel.problems.joined(separator: ", "))")
                    .caption()
                    .lineLimit(2)
                    .help(viewModel.problems.joined(separator: "\n"))
            }
            Spacer(minLength: 12)
            Button("Cancel", action: onCancel)
                .buttonStyle(.framed)
                .keyboardShortcut(.cancelAction)
            Button("Save Profile") { onSave(viewModel.buildProfile()) }
                .buttonStyle(.prominent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!viewModel.isValid)
                .help("Save the profile (⌘↩)")
        }
        .padding(.horizontal, DashboardTheme.margin)
        .padding(.vertical, 12)
    }

    // MARK: - Profile

    private var identity: some View {
        FormSection(String(localized: "Profile")) {
            pair {
                TextInput(label: String(localized: "Name"), text: $viewModel.name, example: String(localized: "Main network"), autofocus: true)
            } _: {
                VStack(alignment: .leading, spacing: 5) {
                    TextInput(label: String(localized: "Group, optional"), text: $viewModel.groupName, example: String(localized: "Workshop"))
                    if !profileStore.groupNames.isEmpty {
                        ActionMenu(String(localized: "Existing groups")) {
                            ForEach(profileStore.groupNames, id: \.self) { name in
                                Button(name) { viewModel.groupName = name }
                            }
                        }
                    }
                }
            }
            pair {
                interfaceMenu
            } _: {
                if let interface = selectedInterface, interface.isActive {
                    Field(label: String(localized: "Current settings of the interface")) {
                        Button("Copy to Profile") { viewModel.populate(from: interface) }
                            .buttonStyle(.framed)
                            .help("Fill in the form with the settings of \(interface.displayName)")
                    }
                }
            }
            Field(label: String(localized: "Icon")) { IconPicker(selected: $viewModel.icon, color: profileColor) }
            Field(label: String(localized: "Color: \(profileColor.label)")) { ColorSwatchPicker(selected: $viewModel.color) }
        }
    }

    private var profileColor: ProfileColor { ProfileColor(rawValue: viewModel.color) ?? .blue }

    private var selectedInterface: NetworkInterface? {
        networkService.interfaces.first { $0.bsdName == viewModel.selectedInterfaceName }
    }

    private var interfaceMenu: some View {
        SelectMenu(
            label: String(localized: "Network interface"),
            options: interfaceNames,
            selection: $viewModel.selectedInterfaceName,
            title: interfaceTitle)
        .onChange(of: viewModel.selectedInterfaceName) { name in
            if let interface = networkService.interfaces.first(where: { $0.bsdName == name }) {
                viewModel.selectedInterfaceDisplayName = interface.displayName
            }
        }
    }

    /// The saved interface is still offered even if it is unplugged.
    private var interfaceNames: [String] {
        let available = networkService.interfaces.map(\.bsdName)
        let current = viewModel.selectedInterfaceName
        return available.contains(current) ? available : [current] + available
    }

    private func interfaceTitle(_ name: String) -> String {
        if name.isEmpty { return String(localized: "Select an interface") }
        let interface = networkService.interfaces.first { $0.bsdName == name }
        return "\(interface?.displayName ?? viewModel.selectedInterfaceDisplayName) (\(name))"
    }

    // MARK: - IPv4

    private var ipv4: some View {
        FormSection(String(localized: "IPv4 address")) {
            RadioGroup(
                label: String(localized: "IPv4 mode"), options: NetworkProfile.IPMode.allCases,
                selection: $viewModel.ipMode, title: \.label)
            if viewModel.ipMode == .staticIP {
                pair {
                    TextInput(
                        label: String(localized: "IP address"), text: $viewModel.ipAddress, example: "192.168.1.100",
                        error: viewModel.ipError, isData: true)
                } _: {
                    TextInput(
                        label: String(localized: "Gateway, optional"), text: $viewModel.gateway, example: "192.168.1.1",
                        error: viewModel.gatewayError, isData: true)
                }
                pair {
                    TextInput(
                        label: String(localized: "Subnet mask"), text: $viewModel.subnetMask, example: "255.255.255.0",
                        error: viewModel.maskError, isData: true)
                } _: {
                    Field(label: String(localized: "Common subnet mask")) {
                        ActionMenu(String(localized: "Select a subnet mask")) {
                            ForEach([8, 16, 24, 25, 26, 28, 30], id: \.self) { prefix in
                                Button("/\(prefix)  \(ProfileFormViewModel.cidrToMask(prefix))") {
                                    viewModel.applyMaskFromCIDR(prefix)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - DNS

    private var dns: some View {
        FormSection("DNS") {
            LazyVGrid(columns: Self.pairColumns, alignment: .leading, spacing: 12) {
                ForEach(viewModel.dnsServers.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 5) {
                        TextInput(
                            label: dnsLabel(index), text: dnsBinding(index),
                            example: index == 0 ? "1.1.1.1" : "8.8.8.8",
                            error: viewModel.dnsError(at: index), isData: true)
                        if index >= 2 {
                            Button("Remove Server") { viewModel.removeDNSServer(at: index) }
                                .buttonStyle(.compact)
                                .accessibilityLabel("Remove the server \(dnsLabel(index))")
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Button("Add Server") { viewModel.addDNSServer() }
                    .buttonStyle(.framed)
                ActionMenu(String(localized: "Public DNS servers")) {
                    ForEach(DNSPreset.all) { preset in
                        Button("\(preset.name)  \(preset.servers.joined(separator: ", "))") {
                            viewModel.applyDNSPreset(preset)
                        }
                    }
                }
            }
            TextInput(
                label: String(localized: "Search domains, optional"), text: $viewModel.searchDomains,
                example: "example.com, example.org", hint: String(localized: "Separated by commas"), isData: true)
        }
    }

    private func dnsLabel(_ index: Int) -> String {
        switch index {
        case 0:  return String(localized: "Primary DNS")
        case 1:  return String(localized: "Secondary DNS")
        default: return "DNS \(index + 1)"
        }
    }

    /// Tolerates an index removed between two renders.
    private func dnsBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { viewModel.dnsServers.indices.contains(index) ? viewModel.dnsServers[index] : "" },
            set: { if viewModel.dnsServers.indices.contains(index) { viewModel.setDNS($0, at: index) } })
    }

    // MARK: - IPv6

    private var ipv6: some View {
        FormSection(String(localized: "IPv6 address")) {
            RadioGroup(
                label: String(localized: "IPv6 mode"), options: NetworkProfile.IPv6Mode.allCases,
                selection: $viewModel.ipv6Mode, title: \.label)
            if viewModel.ipv6Mode == .manual {
                pair {
                    TextInput(
                        label: String(localized: "IPv6 address"), text: $viewModel.ipv6Address, example: "2001:db8::1",
                        error: viewModel.ipv6Error, isData: true)
                } _: {
                    TextInput(
                        label: String(localized: "Prefix length"), text: $viewModel.ipv6PrefixLength, example: "64",
                        error: viewModel.ipv6PrefixError, isData: true)
                }
                TextInput(
                    label: String(localized: "IPv6 gateway"), text: $viewModel.ipv6Gateway, example: "2001:db8::ff",
                    error: viewModel.ipv6GatewayError, isData: true)
            }
        }
    }

    // MARK: - Proxy

    private var proxy: some View {
        FormSection(String(localized: "Proxy")) {
            Toggle("Use a proxy", isOn: $viewModel.proxyEnabled).toggleStyle(.square)
            if viewModel.proxyEnabled {
                proxyServer("HTTP", $viewModel.proxyHTTPHost, $viewModel.proxyHTTPPort, viewModel.proxyHTTPPortError, example: "8080")
                Toggle("Use the same server for HTTPS", isOn: $viewModel.proxyHTTPSReusesHTTP)
                    .toggleStyle(.square)
                if !viewModel.proxyHTTPSReusesHTTP {
                    proxyServer("HTTPS", $viewModel.proxyHTTPSHost, $viewModel.proxyHTTPSPort, viewModel.proxyHTTPSPortError, example: "8443")
                }
                proxyServer("SOCKS", $viewModel.proxySOCKSHost, $viewModel.proxySOCKSPort, viewModel.proxySOCKSPortError, example: "1080")
                TextInput(
                    label: String(localized: "Automatic configuration URL (PAC)"), text: $viewModel.proxyPACURL,
                    example: "http://proxy.example.com/proxy.pac", isData: true)
                TextInput(
                    label: String(localized: "Bypass domains"), text: $viewModel.proxyBypassDomains,
                    example: "*.local, 169.254/16", hint: String(localized: "Separated by commas"), isData: true)
            }
        }
    }

    private func proxyServer(
        _ name: String, _ host: Binding<String>, _ port: Binding<String>, _ error: String?, example: String
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            TextInput(label: String(localized: "\(name) host"), text: host, example: "proxy.example.com", isData: true)
            TextInput(label: String(localized: "\(name) port"), text: port, example: example, error: error, isData: true)
                .frame(width: 130)
        }
    }

    // MARK: - Wi-Fi switching

    private var autoSwitch: some View {
        FormSection(String(localized: "Wi-Fi switching")) {
            Toggle("Apply this profile when the Mac joins a Wi-Fi network", isOn: $viewModel.isAutoSwitchEnabled)
                .toggleStyle(.square)
            if viewModel.isAutoSwitchEnabled {
                TextInput(
                    label: String(localized: "Wi-Fi network names"), text: $viewModel.autoSwitchSSIDsText,
                    example: String(localized: "Home, Office"), hint: String(localized: "Separated by commas"))
                if let ssid = networkService.interfaces.first(where: { $0.type == .wifi })?.ssid, !ssid.isEmpty {
                    Button("Add “\(ssid)”") { addSSID(ssid) }
                        .buttonStyle(.framed)
                }
                Stepper(
                    "Priority: \(viewModel.autoSwitchPriority)",
                    value: $viewModel.autoSwitchPriority, in: 0...100, step: 5)
                Text("If several profiles use the same Wi-Fi network, the lowest number wins.")
                    .caption()
                    .fixedSize(horizontal: false, vertical: true)
                LocationPermissionNotice()
            }
        }
    }

    private func addSSID(_ ssid: String) {
        let existing = viewModel.autoSwitchSSIDsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if !existing.contains(ssid) {
            viewModel.autoSwitchSSIDsText = (existing + [ssid]).joined(separator: ", ")
        }
    }

    // MARK: - Notes

    private var notes: some View {
        FormSection(String(localized: "Notes")) {
            TextEditor(text: $viewModel.notes)
                .font(DashboardTheme.bodyFont)
                .scrollContentBackground(.hidden)
                .focused($isNotesFocused)
                // Aligns the text with the other fields.
                .padding(.leading, -5)
                .frame(minHeight: 64)
                .modifier(FieldLine(isFocused: isNotesFocused))
                .accessibilityLabel("Notes")
        }
    }

    // MARK: - Columns

    private static let pairColumns = [
        GridItem(.flexible(), spacing: 14, alignment: .topLeading),
        GridItem(.flexible(), spacing: 14, alignment: .topLeading)
    ]

    /// Two fields of the same width.
    private func pair<First: View, Second: View>(
        @ViewBuilder _ first: () -> First, @ViewBuilder _ second: () -> Second
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            first().frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) { second() }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - ActionMenu

/// Menu of ready-made values.
private struct ActionMenu<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        Menu { content } label: { Text("\(title)  ▾") }
            .menuStyle(.button)
            .buttonStyle(.framed)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(title)
    }
}

// MARK: - Icon

private struct IconPicker: View {
    @Binding var selected: String
    let color: ProfileColor

    private static let icons: [(symbol: String, name: String)] = [
        ("network", String(localized: "Network")), ("wifi", "Wi-Fi"), ("cable.connector", "Ethernet"),
        ("bolt.horizontal", "Thunderbolt"), ("building.2", String(localized: "Office")), ("house", String(localized: "Home")),
        ("airplane", String(localized: "Travel")), ("briefcase", String(localized: "Business")), ("lock.shield", String(localized: "Security")),
        ("globe", "Internet"), ("server.rack", String(localized: "Server")),
        ("point.3.connected.trianglepath.dotted", String(localized: "Mesh"))
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Self.icons, id: \.symbol) { icon in
                PickerCell(name: icon.name, isSelected: selected == icon.symbol) {
                    selected = icon.symbol
                } content: {
                    ProfileIcon(icon: icon.symbol, color: color, size: 15).frame(width: 28, height: 24)
                }
            }
        }
    }
}

// MARK: - Color

private struct ColorSwatchPicker: View {
    @Binding var selected: String

    var body: some View {
        HStack(spacing: 6) {
            // Red, orange, yellow and green are reserved for states.
            ForEach(ProfileColor.available) { color in
                PickerCell(name: color.label, isSelected: selected == color.rawValue) {
                    selected = color.rawValue
                } content: {
                    Rectangle()
                        .fill(color.color)
                        .frame(width: 16, height: 16)
                        .frame(width: 28, height: 24)
                }
            }
        }
    }
}

/// Same look as the tabs: 3 px under the selected choice, softened rule on hover.
private struct PickerCell<Content: View>: View {
    let name: String
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                content
                Rectangle()
                    .fill(isSelected ? DashboardTheme.ink : DashboardTheme.separation)
                    .frame(height: DashboardTheme.Stroke.strong)
                    .opacity(isSelected || isHovered ? 1 : 0)
            }
            .frame(width: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Preview

#Preview {
    ProfileFormView(viewModel: ProfileFormViewModel(), onSave: { _ in }, onCancel: {})
        .environmentObject(NetworkService())
        .environmentObject(ProfileStore(storage: .ephemeral()))
}
