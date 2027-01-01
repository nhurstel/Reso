import SwiftUI

// MARK: - InterfaceDetailView

struct InterfaceDetailView: View {
    let interface: NetworkInterface
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var profileStore: ProfileStore

    @State private var confirmsDHCP = false
    /// Selected field: the address is being edited.
    @State private var editedField: AddressEditor.Field?

    private var usesManualAddress: Bool { interface.ipv4Method == .manual }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rule()
            ScrollView {
                VStack(alignment: .leading, spacing: DashboardTheme.margin) {
                    address
                    dns
                    hardware
                    relatedProfiles
                }
                .padding(DashboardTheme.margin)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(interface.displayName) {
                if interface.isActive { StatusLabel(.normal, String(localized: "Connected")) } else { Text("Not connected") }
            }
            HStack(spacing: 10) {
                Button("Save as Profile") {
                    profileVM.saveAsProfile(interface)
                    vm.selectedSidebarItem = .profiles
                }
                // While editing, the main action is "Apply Address".
                .buttonStyle(editedField == nil ? .prominent : .framed)
                .help("Create a profile with the settings of this interface (⇧⌘S)")

                if interface.isActive { dhcpButton }
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.bottom, 14)
        }
    }

    private var dhcpButton: some View {
        let isBusy = profileVM.operation == .renewDHCP(interface: interface.bsdName)
        return ActionButton(usesManualAddress ? String(localized: "Switch to DHCP…") : String(localized: "Renew DHCP Lease"), isBusy: isBusy) {
            if usesManualAddress { confirmsDHCP = true } else { profileVM.renewDHCP(interface: interface) }
        }
        .buttonStyle(.framed)
        .disabled(profileVM.isApplying && !isBusy)
        .help(usesManualAddress
            ? "Replace the fixed address with an automatic address"
            : "Request a new address from the DHCP server")
        .confirmationDialog(
            "Switch \(interface.displayName) to DHCP?", isPresented: $confirmsDHCP, titleVisibility: .visible
        ) {
            Button("Switch to DHCP", role: .destructive) { profileVM.renewDHCP(interface: interface) }
            Button("Keep Fixed Address", role: .cancel) {}
        } message: {
            Text("The fixed address \(interface.ipDisplay) will be replaced. To reuse it, save it as a profile first.")
        }
    }

    // MARK: - Address

    private var address: some View {
        DataSection(String(localized: "Address")) {
            if let method = methodLabel { DataRow(String(localized: "Mode"), method, isData: false, isCopyable: false) }
            if let editedField {
                AddressEditor(interface: interface, initialField: editedField) { self.editedField = nil }
            } else {
                editableRow(String(localized: "IP address"), interface.ipv4Address, .address)
                editableRow(String(localized: "Subnet mask"), interface.subnetMask == nil ? nil : interface.subnetDisplay, .mask)
                editableRow(String(localized: "Gateway"), interface.gateway, .gateway)
            }
            if let ipv6 = interface.ipv6Address { DataRow(String(localized: "IPv6 address"), ipv6) }
        }
    }

    private func editableRow(_ label: String, _ value: String?, _ field: AddressEditor.Field) -> some View {
        DataRow(
            label, value ?? Measure.absent, isCopyable: value != nil,
            onEdit: interface.canEditAddress ? { edit(field) } : nil)
    }

    private func edit(_ field: AddressEditor.Field) {
        // The interface loses its address for a moment during the change: without an explicit
        // selection, the screen would move to another interface and the entry would be lost.
        vm.selectedInterface = interface
        editedField = field
    }

    private var methodLabel: String? {
        switch interface.ipv4Method {
        case .dhcp:   return String(localized: "Automatic (DHCP)")
        case .manual: return String(localized: "Manual")
        case .other:  return String(localized: "Other")
        case nil:     return nil
        }
    }

    // MARK: - DNS and hardware

    private var dns: some View {
        DataSection("DNS") {
            if interface.dns.isEmpty { row(String(localized: "Servers"), nil) }
            ForEach(Array(interface.dns.enumerated()), id: \.offset) { index, server in
                DataRow(index == 0 ? String(localized: "Primary DNS") : String(localized: "Secondary DNS \(index)"), server)
            }
        }
    }

    private var hardware: some View {
        DataSection(String(localized: "Hardware")) {
            if interface.type == .wifi { row(String(localized: "Wi-Fi network (SSID)"), interface.ssid, isData: false) }
            DataRow(String(localized: "Type"), interface.type.label, isData: false, isCopyable: false)
            DataRow(String(localized: "BSD name"), interface.bsdName)
            row(String(localized: "MAC address"), interface.macAddress?.lowercased())
        }
    }

    /// A missing value is shown as a dash, without a copy action.
    private func row(_ label: String, _ value: String?, isData: Bool = true) -> some View {
        DataRow(label, value ?? Measure.absent, isData: isData, isCopyable: value != nil)
    }

    @ViewBuilder
    private var relatedProfiles: some View {
        let profiles = profileStore.profilesForInterface(interface.bsdName)
        if !profiles.isEmpty {
            DataSection(String(localized: "Associated profiles: \(profiles.count)")) {
                ForEach(profiles) { profile in
                    Button(profile.name) {
                        profileVM.toggleProfileSelection(profile, extend: false)
                        vm.selectedSidebarItem = .profiles
                    }
                    .buttonStyle(.textLink)
                    .frame(minHeight: 26)
                    .accessibilityHint("Shows the profile")
                }
            }
        }
    }
}

// MARK: - Editing the address

/// Return applies, Escape cancels. Stays open if applying fails: the entry is not lost.
struct AddressEditor: View {
    enum Field { case address, mask, gateway }

    let interface: NetworkInterface
    let initialField: Field
    let onClose: () -> Void
    @EnvironmentObject var profileVM: ProfileViewModel
    @State private var settings: AddressSettings

    init(interface: NetworkInterface, initialField: Field, onClose: @escaping () -> Void) {
        self.interface = interface
        self.initialField = initialField
        self.onClose = onClose
        _settings = State(initialValue: AddressSettings(interface))
    }

    private var isBusy: Bool { profileVM.operation == .setAddress(interface: interface.bsdName) }

    /// Without a change, macOS would ask for a password for nothing.
    private var canApply: Bool {
        settings.isValid && !profileVM.isApplying
            && (interface.ipv4Method != .manual || settings.trimmed != AddressSettings(interface))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                input(String(localized: "IP address"), $settings.address, "192.168.1.100", settings.addressError, .address)
                input(String(localized: "Subnet mask"), $settings.mask, "255.255.255.0", settings.maskError, .mask)
                input(String(localized: "Gateway"), $settings.gateway, String(localized: "Optional"), settings.gatewayError, .gateway)
            }
            if settings.isGatewayOutsideSubnet {
                StatusLabel(.alert, String(localized: "Gateway outside the subnet"))
                    .padding(.leading, 3)
            }
            if interface.ipv4Method != .manual {
                Text("The interface will switch to manual mode. The current DNS servers will be kept.")
                    .caption()
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                ActionButton(String(localized: "Apply Address"), isBusy: isBusy, action: apply)
                    .buttonStyle(.prominent)
                    .disabled(!canApply && !isBusy)
                    .help("Apply to the interface \(interface.displayName) (↩)")
                Button("Cancel", action: onClose)
                    .buttonStyle(.framed)
                    .disabled(isBusy)
                    .help("Revert to the current values (esc)")
            }
        }
        .padding(.vertical, 8)
        .onExitCommand { if !isBusy { onClose() } }
        .onChange(of: isBusy) { busy in
            if !busy && profileVM.applyError == nil { onClose() }
        }
    }

    private func input(
        _ label: String, _ text: Binding<String>, _ example: String, _ error: String?, _ field: Field
    ) -> some View {
        TextInput(
            label: label, text: text, example: example, error: error, isData: true,
            autofocus: field == initialField, onSubmit: apply)
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(isBusy)
    }

    private func apply() {
        guard canApply else { return }
        profileVM.setAddress(settings.trimmed, interface: interface)
    }
}

// MARK: - Preview

#Preview {
    InterfaceDetailView(interface: .mockWifi)
        .environmentObject(MainViewModel())
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
        .environmentObject(ProfileStore(storage: .ephemeral()))
        .appSurface()
        .frame(width: 600, height: 700)
}
