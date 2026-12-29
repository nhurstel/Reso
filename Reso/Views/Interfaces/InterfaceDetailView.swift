import SwiftUI

// MARK: - InterfaceDetailView

struct InterfaceDetailView: View {
    let interface: NetworkInterface
    @EnvironmentObject var vm: MainViewModel
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var profileStore: ProfileStore

    @State private var confirmsDHCP = false
    /// Champ sélectionné : l'adresse est en cours de modification.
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

    // MARK: - En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(interface.displayName) {
                if interface.isActive { StatusLabel(.normal, "Active") } else { Text("Inactive") }
            }
            HStack(spacing: 10) {
                Button("Enregistrer sous profil") {
                    profileVM.saveAsProfile(interface)
                    vm.selectedSidebarItem = .profiles
                }
                // Pendant la modification, l'action principale est « Appliquer l’adresse ».
                .buttonStyle(editedField == nil ? .prominent : .framed)
                .help("Créer un profil avec les réglages de cette interface (⇧⌘S)")

                if interface.isActive { dhcpButton }
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.bottom, 14)
        }
    }

    private var dhcpButton: some View {
        let isBusy = profileVM.operation == .renewDHCP(interface: interface.bsdName)
        return ActionButton(usesManualAddress ? "Passer en DHCP…" : "Renouveler le bail DHCP", isBusy: isBusy) {
            if usesManualAddress { confirmsDHCP = true } else { profileVM.renewDHCP(interface: interface) }
        }
        .buttonStyle(.framed)
        .disabled(profileVM.isApplying && !isBusy)
        .help(usesManualAddress
            ? "Remplacer l’adresse fixe par une adresse automatique"
            : "Demander une nouvelle adresse au serveur DHCP")
        .confirmationDialog(
            "Passer \(interface.displayName) en DHCP ?", isPresented: $confirmsDHCP, titleVisibility: .visible
        ) {
            Button("Passer en DHCP", role: .destructive) { profileVM.renewDHCP(interface: interface) }
            Button("Conserver l’adresse fixe", role: .cancel) {}
        } message: {
            Text("L’adresse fixe \(interface.ipDisplay) sera remplacée. Pour la réutiliser, l’enregistrer d’abord sous un profil.")
        }
    }

    // MARK: - Adresse

    private var address: some View {
        DataSection("Adresse") {
            if let method = methodLabel { DataRow("Mode", method, isData: false, isCopyable: false) }
            if let editedField {
                AddressEditor(interface: interface, initialField: editedField) { self.editedField = nil }
            } else {
                editableRow("Adresse IP", interface.ipv4Address, .address)
                editableRow("Masque", interface.subnetMask == nil ? nil : interface.subnetDisplay, .mask)
                editableRow("Passerelle", interface.gateway, .gateway)
            }
            if let ipv6 = interface.ipv6Address { DataRow("Adresse IPv6", ipv6) }
        }
    }

    private func editableRow(_ label: String, _ value: String?, _ field: AddressEditor.Field) -> some View {
        DataRow(
            label, value ?? Measure.absent, isCopyable: value != nil,
            onEdit: interface.canEditAddress ? { edit(field) } : nil)
    }

    private func edit(_ field: AddressEditor.Field) {
        // L'interface perd son adresse un instant pendant le changement : sans sélection
        // explicite, l'écran passerait à une autre interface et la saisie serait perdue.
        vm.selectedInterface = interface
        editedField = field
    }

    private var methodLabel: String? {
        switch interface.ipv4Method {
        case .dhcp:   return "Automatique (DHCP)"
        case .manual: return "Manuel"
        case .other:  return "Autre"
        case nil:     return nil
        }
    }

    // MARK: - DNS et matériel

    private var dns: some View {
        DataSection("DNS") {
            if interface.dns.isEmpty { row("Serveurs", nil) }
            ForEach(Array(interface.dns.enumerated()), id: \.offset) { index, server in
                DataRow(index == 0 ? "DNS primaire" : "DNS secondaire \(index)", server)
            }
        }
    }

    private var hardware: some View {
        DataSection("Matériel") {
            if interface.type == .wifi { row("Réseau Wi-Fi (SSID)", interface.ssid, isData: false) }
            DataRow("Type", interface.type.rawValue, isData: false, isCopyable: false)
            DataRow("Nom BSD", interface.bsdName)
            row("Adresse MAC", interface.macAddress?.lowercased())
        }
    }

    /// Une valeur absente est indiquée par un tiret, sans action de copie.
    private func row(_ label: String, _ value: String?, isData: Bool = true) -> some View {
        DataRow(label, value ?? Measure.absent, isData: isData, isCopyable: value != nil)
    }

    @ViewBuilder
    private var relatedProfiles: some View {
        let profiles = profileStore.profilesForInterface(interface.bsdName)
        if !profiles.isEmpty {
            DataSection("Profils associés : \(profiles.count)") {
                ForEach(profiles) { profile in
                    Button(profile.name) {
                        profileVM.toggleProfileSelection(profile, extend: false)
                        vm.selectedSidebarItem = .profiles
                    }
                    .buttonStyle(.textLink)
                    .frame(minHeight: 26)
                    .accessibilityHint("Affiche le profil")
                }
            }
        }
    }
}

// MARK: - Modification de l'adresse

/// Entrée applique, Échap annule. Reste ouvert si l'application échoue : la saisie n'est pas perdue.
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

    /// Sans changement, macOS demanderait un mot de passe pour rien.
    private var canApply: Bool {
        settings.isValid && !profileVM.isApplying
            && (interface.ipv4Method != .manual || settings.trimmed != AddressSettings(interface))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                input("Adresse IP", $settings.address, "192.168.1.100", settings.addressError, .address)
                input("Masque", $settings.mask, "255.255.255.0", settings.maskError, .mask)
                input("Passerelle", $settings.gateway, "Facultative", settings.gatewayError, .gateway)
            }
            if settings.isGatewayOutsideSubnet {
                StatusLabel(.alert, "Passerelle hors du sous-réseau")
                    .padding(.leading, 3)
            }
            if interface.ipv4Method != .manual {
                Text("L’interface passera en mode manuel. Les serveurs DNS actuels seront conservés.")
                    .caption()
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                ActionButton("Appliquer l’adresse", isBusy: isBusy, action: apply)
                    .buttonStyle(.prominent)
                    .disabled(!canApply && !isBusy)
                    .help("Appliquer à l’interface \(interface.displayName) (↩)")
                Button("Annuler", action: onClose)
                    .buttonStyle(.framed)
                    .disabled(isBusy)
                    .help("Revenir aux valeurs actuelles (échap)")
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
