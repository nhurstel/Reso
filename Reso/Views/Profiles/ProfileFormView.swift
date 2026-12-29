import SwiftUI

// MARK: - ProfileFormView
// Création et modification d'un profil.

struct ProfileFormView: View {
    /// @StateObject : la feuille est reconstruite à chaque rafraîchissement réseau,
    /// un objet recréé à ce moment effacerait la saisie.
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
            PageHeader(viewModel.existingId == nil ? "Nouveau profil" : "Modifier le profil")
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

    // MARK: - Pied

    private var footer: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            // Un champ vide n'est pas une erreur : la liste indique ce qui reste à saisir.
            if !viewModel.problems.isEmpty {
                Text("À compléter : \(viewModel.problems.joined(separator: ", "))")
                    .caption()
                    .lineLimit(2)
                    .help(viewModel.problems.joined(separator: "\n"))
            }
            Spacer(minLength: 12)
            Button("Annuler", action: onCancel)
                .buttonStyle(.framed)
                .keyboardShortcut(.cancelAction)
            Button("Enregistrer le profil") { onSave(viewModel.buildProfile()) }
                .buttonStyle(.prominent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!viewModel.isValid)
                .help("Enregistrer le profil (⌘↩)")
        }
        .padding(.horizontal, DashboardTheme.margin)
        .padding(.vertical, 12)
    }

    // MARK: - Profil

    private var identity: some View {
        FormSection("Profil") {
            pair {
                TextInput(label: "Nom", text: $viewModel.name, example: "Studio A", autofocus: true)
            } _: {
                VStack(alignment: .leading, spacing: 5) {
                    TextInput(label: "Groupe, facultatif", text: $viewModel.groupName, example: "Tournée")
                    if !profileStore.groupNames.isEmpty {
                        ActionMenu("Groupes existants") {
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
                    Field(label: "Réglages actuels de l’interface") {
                        Button("Copier dans le profil") { viewModel.populate(from: interface) }
                            .buttonStyle(.framed)
                            .help("Remplir le formulaire avec les réglages de \(interface.displayName)")
                    }
                }
            }
            Field(label: "Icône") { IconPicker(selected: $viewModel.icon, color: profileColor) }
            Field(label: "Couleur : \(profileColor.label)") { ColorSwatchPicker(selected: $viewModel.color) }
        }
    }

    private var profileColor: ProfileColor { ProfileColor(rawValue: viewModel.color) ?? .blue }

    private var selectedInterface: NetworkInterface? {
        networkService.interfaces.first { $0.bsdName == viewModel.selectedInterfaceName }
    }

    private var interfaceMenu: some View {
        SelectMenu(
            label: "Interface réseau",
            options: interfaceNames,
            selection: $viewModel.selectedInterfaceName,
            title: interfaceTitle)
        .onChange(of: viewModel.selectedInterfaceName) { name in
            if let interface = networkService.interfaces.first(where: { $0.bsdName == name }) {
                viewModel.selectedInterfaceDisplayName = interface.displayName
            }
        }
    }

    /// L'interface enregistrée reste proposée même si elle est débranchée.
    private var interfaceNames: [String] {
        let available = networkService.interfaces.map(\.bsdName)
        let current = viewModel.selectedInterfaceName
        return available.contains(current) ? available : [current] + available
    }

    private func interfaceTitle(_ name: String) -> String {
        if name.isEmpty { return "Sélectionner une interface" }
        let interface = networkService.interfaces.first { $0.bsdName == name }
        return "\(interface?.displayName ?? viewModel.selectedInterfaceDisplayName) (\(name))"
    }

    // MARK: - IPv4

    private var ipv4: some View {
        FormSection("Adresse IPv4") {
            RadioGroup(
                label: "Mode IPv4", options: NetworkProfile.IPMode.allCases,
                selection: $viewModel.ipMode, title: \.rawValue)
            if viewModel.ipMode == .staticIP {
                pair {
                    TextInput(
                        label: "Adresse IP", text: $viewModel.ipAddress, example: "192.168.1.100",
                        error: viewModel.ipError, isData: true)
                } _: {
                    TextInput(
                        label: "Passerelle, facultative", text: $viewModel.gateway, example: "192.168.1.1",
                        error: viewModel.gatewayError, isData: true)
                }
                pair {
                    TextInput(
                        label: "Masque de sous-réseau", text: $viewModel.subnetMask, example: "255.255.255.0",
                        error: viewModel.maskError, isData: true)
                } _: {
                    Field(label: "Masque courant") {
                        ActionMenu("Sélectionner un masque") {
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
                            Button("Retirer le serveur") { viewModel.removeDNSServer(at: index) }
                                .buttonStyle(.compact)
                                .accessibilityLabel("Retirer le serveur \(dnsLabel(index))")
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Button("Ajouter un serveur") { viewModel.addDNSServer() }
                    .buttonStyle(.framed)
                ActionMenu("Serveurs DNS publics") {
                    ForEach(DNSPreset.all) { preset in
                        Button("\(preset.name)  \(preset.servers.joined(separator: ", "))") {
                            viewModel.applyDNSPreset(preset)
                        }
                    }
                }
            }
            TextInput(
                label: "Domaines de recherche, facultatifs", text: $viewModel.searchDomains,
                example: "example.com, example.org", hint: "Séparés par des virgules", isData: true)
        }
    }

    private func dnsLabel(_ index: Int) -> String {
        switch index {
        case 0:  return "DNS primaire"
        case 1:  return "DNS secondaire"
        default: return "DNS \(index + 1)"
        }
    }

    /// Tolère un index retiré entre deux rendus.
    private func dnsBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { viewModel.dnsServers.indices.contains(index) ? viewModel.dnsServers[index] : "" },
            set: { if viewModel.dnsServers.indices.contains(index) { viewModel.setDNS($0, at: index) } })
    }

    // MARK: - IPv6

    private var ipv6: some View {
        FormSection("Adresse IPv6") {
            RadioGroup(
                label: "Mode IPv6", options: NetworkProfile.IPv6Mode.allCases,
                selection: $viewModel.ipv6Mode, title: \.rawValue)
            if viewModel.ipv6Mode == .manual {
                pair {
                    TextInput(
                        label: "Adresse IPv6", text: $viewModel.ipv6Address, example: "2001:db8::1",
                        error: viewModel.ipv6Error, isData: true)
                } _: {
                    TextInput(
                        label: "Longueur du préfixe", text: $viewModel.ipv6PrefixLength, example: "64",
                        error: viewModel.ipv6PrefixError, isData: true)
                }
            }
        }
    }

    // MARK: - Proxy

    private var proxy: some View {
        FormSection("Proxy") {
            Toggle("Utiliser un proxy", isOn: $viewModel.proxyEnabled).toggleStyle(.square)
            if viewModel.proxyEnabled {
                proxyServer("HTTP", $viewModel.proxyHTTPHost, $viewModel.proxyHTTPPort, viewModel.proxyHTTPPortError, example: "8080")
                Toggle("Utiliser le même serveur pour HTTPS", isOn: $viewModel.proxyHTTPSReusesHTTP)
                    .toggleStyle(.square)
                if !viewModel.proxyHTTPSReusesHTTP {
                    proxyServer("HTTPS", $viewModel.proxyHTTPSHost, $viewModel.proxyHTTPSPort, viewModel.proxyHTTPSPortError, example: "8443")
                }
                proxyServer("SOCKS", $viewModel.proxySOCKSHost, $viewModel.proxySOCKSPort, viewModel.proxySOCKSPortError, example: "1080")
                TextInput(
                    label: "URL de configuration automatique (PAC)", text: $viewModel.proxyPACURL,
                    example: "http://proxy.example.com/proxy.pac", isData: true)
                TextInput(
                    label: "Domaines de contournement", text: $viewModel.proxyBypassDomains,
                    example: "*.local, 169.254/16", hint: "Séparés par des virgules", isData: true)
            }
        }
    }

    private func proxyServer(
        _ name: String, _ host: Binding<String>, _ port: Binding<String>, _ error: String?, example: String
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            TextInput(label: "Hôte \(name)", text: host, example: "proxy.example.com", isData: true)
            TextInput(label: "Port \(name)", text: port, example: example, error: error, isData: true)
                .frame(width: 130)
        }
    }

    // MARK: - Application automatique

    private var autoSwitch: some View {
        FormSection("Application automatique") {
            Toggle("Appliquer ce profil selon le réseau Wi-Fi", isOn: $viewModel.isAutoSwitchEnabled)
                .toggleStyle(.square)
            if viewModel.isAutoSwitchEnabled {
                TextInput(
                    label: "Noms de réseau Wi-Fi (SSID)", text: $viewModel.autoSwitchSSIDsText,
                    example: "Studio, Bureau", hint: "Séparés par des virgules")
                if let ssid = networkService.interfaces.first(where: { $0.type == .wifi })?.ssid, !ssid.isEmpty {
                    Button("Ajouter le réseau « \(ssid) »") { addSSID(ssid) }
                        .buttonStyle(.framed)
                }
                Stepper(
                    "Priorité, de 0 à 100 : \(viewModel.autoSwitchPriority)",
                    value: $viewModel.autoSwitchPriority, in: 0...100, step: 5)
                Text("Si plusieurs profils correspondent au même réseau, la valeur la plus faible est prioritaire. Par défaut : 50.")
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
        FormSection("Notes") {
            TextEditor(text: $viewModel.notes)
                .font(DashboardTheme.bodyFont)
                .scrollContentBackground(.hidden)
                .focused($isNotesFocused)
                // Aligne le texte sur les autres champs.
                .padding(.leading, -5)
                .frame(minHeight: 64)
                .modifier(FieldLine(isFocused: isNotesFocused))
                .accessibilityLabel("Notes")
        }
    }

    // MARK: - Colonnes

    private static let pairColumns = [
        GridItem(.flexible(), spacing: 14, alignment: .topLeading),
        GridItem(.flexible(), spacing: 14, alignment: .topLeading)
    ]

    /// Deux champs de même largeur.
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

/// Menu de valeurs prêtes à l'emploi.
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

// MARK: - Icône

private struct IconPicker: View {
    @Binding var selected: String
    let color: ProfileColor

    private static let icons: [(symbol: String, name: String)] = [
        ("network", "Réseau"), ("wifi", "Wi-Fi"), ("cable.connector", "Ethernet"),
        ("bolt.horizontal", "Thunderbolt"), ("building.2", "Bureau"), ("house", "Domicile"),
        ("airplane", "Déplacement"), ("briefcase", "Mission"), ("lock.shield", "Sécurité"),
        ("globe", "Internet"), ("server.rack", "Serveur"),
        ("point.3.connected.trianglepath.dotted", "Maillage")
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

// MARK: - Couleur

private struct ColorSwatchPicker: View {
    @Binding var selected: String

    var body: some View {
        HStack(spacing: 6) {
            // Le rouge, l'orange, le jaune et le vert sont réservés aux états.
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

/// Présentation des onglets : 3 px sous le choix retenu, filet adouci au survol.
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
