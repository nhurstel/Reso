import SwiftUI

// MARK: - ProfileFormView
// Formulaire de création / édition d'un profil — style dashboard

private enum ProfileFormField { case name }

struct ProfileFormView: View {
    /// @StateObject : la feuille est reconstruite à chaque rafraîchissement réseau,
    /// un objet recréé à ce moment effacerait la saisie.
    @StateObject private var viewModel: ProfileFormViewModel
    private let onSave: (NetworkProfile) -> Void
    private let onCancel: () -> Void

    @EnvironmentObject var networkService: NetworkService
    @FocusState private var focusedField: ProfileFormField?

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
        VStack(spacing: 0) {
            // Header bar
            HStack {
                Button("Annuler", action: onCancel)
                    .buttonStyle(DashboardSecondaryButtonStyle())

                Spacer()

                Text(viewModel.existingId == nil ? "Nouveau profil" : "Modification du profil")
                    .font(.headline)
                    .foregroundStyle(DashboardTheme.textPrimary)

                Spacer()

                if let problem = viewModel.problems.first {
                    Text(problem)
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textTertiary)
                        .transition(.opacity)
                }

                Button("Enregistrer") {
                    onSave(viewModel.buildProfile())
                }
                .buttonStyle(DashboardPrimaryButtonStyle())
                .disabled(!viewModel.isValid)
                .animation(DashboardTheme.prefersReducedMotion ? nil : .easeInOut(duration: 0.2), value: viewModel.isValid)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            DashboardDivider()

            // Form content
            ScrollView {
                VStack(spacing: 16) {

                    // Identité
                    FormSection("Identité") {
                        HStack {
                            IconPicker(selected: $viewModel.icon, color: ProfileColor(rawValue: viewModel.color) ?? .blue)
                            DashboardTextField(placeholder: "Nom du profil", text: $viewModel.name)
                                .focused($focusedField, equals: .name)
                        }
                        ColorSwatchPicker(selected: $viewModel.color)
                        DashboardTextField(placeholder: "Groupe (facultatif)", text: $viewModel.groupName)
                    }

                    // Interface
                    FormSection("Interface réseau") {
                        Picker("Interface", selection: $viewModel.selectedInterfaceName) {
                            Text("Sélectionner…").tag("")
                            ForEach(networkService.interfaces) { iface in
                                Label(iface.displayName, systemImage: iface.type.icon)
                                    .tag(iface.bsdName)
                            }
                        }
                        .onChange(of: viewModel.selectedInterfaceName) { newName in
                            if let iface = networkService.interfaces.first(where: { $0.bsdName == newName }) {
                                viewModel.selectedInterfaceDisplayName = iface.displayName
                            }
                        }

                        if !viewModel.selectedInterfaceName.isEmpty {
                            if let iface = networkService.interfaces.first(where: { $0.bsdName == viewModel.selectedInterfaceName }),
                               iface.isActive {
                                Button("Importer la configuration actuelle") {
                                    viewModel.populate(from: iface)
                                }
                                .buttonStyle(DashboardSecondaryButtonStyle())
                            }
                        }
                    }

                    // IPv4
                    FormSection("IPv4") {
                        Picker("Mode", selection: $viewModel.ipMode) {
                            ForEach(NetworkProfile.IPMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        if viewModel.ipMode == .staticIP {
                            ValidatedField(
                                label: "Adresse IP",
                                text: $viewModel.ipAddress,
                                error: viewModel.ipError,
                                placeholder: "192.168.1.100"
                            )
                            ValidatedField(
                                label: "Masque de sous-réseau",
                                text: $viewModel.subnetMask,
                                error: viewModel.maskError,
                                placeholder: "255.255.255.0"
                            )
                            ValidatedField(
                                label: "Passerelle",
                                text: $viewModel.gateway,
                                error: viewModel.gatewayError,
                                placeholder: "192.168.1.1"
                            )

                            Menu("Masques courants") {
                                ForEach([8, 16, 24, 25, 26, 28, 30], id: \.self) { cidr in
                                    Button("/\(cidr) · \(ProfileFormViewModel.cidrToMask(cidr))") {
                                        viewModel.applyMaskFromCIDR(cidr)
                                    }
                                }
                            }
                            .font(.callout)
                            .foregroundStyle(DashboardTheme.textSecondary)
                        }
                    }

                    // DNS
                    FormSection("DNS") {
                        ForEach(viewModel.dnsServers.indices, id: \.self) { index in
                            HStack(alignment: .top, spacing: 8) {
                                ValidatedField(
                                    label: dnsLabel(index),
                                    text: dnsBinding(index),
                                    error: viewModel.dnsError(at: index),
                                    placeholder: index == 0 ? "1.1.1.1" : "8.8.8.8"
                                )
                                if index >= 2 {
                                    Button {
                                        viewModel.removeDNSServer(at: index)
                                    } label: {
                                        Image(systemName: "minus.circle")
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(DashboardTheme.textSecondary)
                                    .accessibilityLabel("Supprimer \(dnsLabel(index))")
                                }
                            }
                        }

                        Button("Ajouter un serveur") { viewModel.addDNSServer() }
                            .buttonStyle(DashboardSecondaryButtonStyle())

                        Menu("Serveurs DNS publics") {
                            ForEach(DNSPreset.all) { preset in
                                Button {
                                    viewModel.applyDNSPreset(preset)
                                } label: {
                                    Label(
                                        "\(preset.name) — \(preset.servers.joined(separator: " / "))",
                                        systemImage: preset.icon
                                    )
                                }
                            }
                        }
                        .font(.callout)
                        .foregroundStyle(DashboardTheme.textSecondary)

                        DashboardTextField(placeholder: "Domaines de recherche (séparés par des virgules)", text: $viewModel.searchDomains)
                    }

                    // IPv6
                    FormSection("IPv6") {
                        Picker("Mode IPv6", selection: $viewModel.ipv6Mode) {
                            ForEach(NetworkProfile.IPv6Mode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }

                        if viewModel.ipv6Mode == .manual {
                            ValidatedField(
                                label: "Adresse IPv6",
                                text: $viewModel.ipv6Address,
                                error: viewModel.ipv6Error,
                                placeholder: "2001:db8::1"
                            )
                            ValidatedField(
                                label: "Longueur du préfixe",
                                text: $viewModel.ipv6PrefixLength,
                                error: viewModel.ipv6PrefixError,
                                placeholder: "64"
                            )
                        }
                    }

                    // Proxy
                    FormSection("Proxy") {
                        Toggle("Activer le proxy", isOn: $viewModel.proxyEnabled)
                            .foregroundStyle(DashboardTheme.textPrimary)

                        if viewModel.proxyEnabled {
                            ProxyGroupBox("HTTP") {
                                ValidatedField(label: "Hôte", text: $viewModel.proxyHTTPHost, error: nil, placeholder: "proxy.example.com")
                                ValidatedField(label: "Port", text: $viewModel.proxyHTTPPort, error: viewModel.proxyHTTPPortError, placeholder: "8080")
                            }

                            ProxyGroupBox("HTTPS") {
                                Toggle("Utiliser la configuration HTTP", isOn: $viewModel.proxyHTTPSReusesHTTP)
                                    .foregroundStyle(DashboardTheme.textPrimary)

                                if !viewModel.proxyHTTPSReusesHTTP {
                                    ValidatedField(label: "Hôte", text: $viewModel.proxyHTTPSHost, error: nil, placeholder: "proxy.example.com")
                                    ValidatedField(label: "Port", text: $viewModel.proxyHTTPSPort, error: viewModel.proxyHTTPSPortError, placeholder: "8443")
                                }
                            }

                            ProxyGroupBox("SOCKS") {
                                ValidatedField(label: "Hôte", text: $viewModel.proxySOCKSHost, error: nil, placeholder: "socks.example.com")
                                ValidatedField(label: "Port", text: $viewModel.proxySOCKSPort, error: viewModel.proxySOCKSPortError, placeholder: "1080")
                            }

                            DashboardTextField(placeholder: "URL de configuration automatique (PAC)", text: $viewModel.proxyPACURL)
                            DashboardTextField(placeholder: "Domaines de contournement (séparés par des virgules)", text: $viewModel.proxyBypassDomains)
                        }
                    }

                    // AutoSwitch
                    FormSection("AutoSwitch") {
                        Toggle("Activer AutoSwitch", isOn: $viewModel.isAutoSwitchEnabled)
                            .foregroundStyle(DashboardTheme.textPrimary)

                        if viewModel.isAutoSwitchEnabled {
                            DashboardTextField(placeholder: "Noms de réseau Wi-Fi (SSID), séparés par des virgules", text: $viewModel.autoSwitchSSIDsText)

                            if let wifiInterface = networkService.interfaces.first(where: { $0.type == .wifi }),
                               let currentSSID = wifiInterface.ssid, !currentSSID.isEmpty {
                                Button("Ajouter le SSID actuel : \(currentSSID)") {
                                    let existing = viewModel.autoSwitchSSIDsText
                                        .split(separator: ",")
                                        .map { $0.trimmingCharacters(in: .whitespaces) }
                                    if !existing.contains(currentSSID) {
                                        if viewModel.autoSwitchSSIDsText.trimmingCharacters(in: .whitespaces).isEmpty {
                                            viewModel.autoSwitchSSIDsText = currentSSID
                                        } else {
                                            viewModel.autoSwitchSSIDsText += ", \(currentSSID)"
                                        }
                                    }
                                }
                                .buttonStyle(DashboardSecondaryButtonStyle())
                            }

                            Stepper(
                                "Priorité : \(viewModel.autoSwitchPriority)",
                                value: $viewModel.autoSwitchPriority, in: 0...100, step: 5)
                                .foregroundStyle(DashboardTheme.textPrimary)
                                .help("Si plusieurs profils correspondent au même réseau, la valeur la plus faible est prioritaire.")

                            LocationPermissionNotice()

                            Text("Le profil est appliqué automatiquement à la connexion à l’un de ces réseaux.")
                                .font(.caption)
                                .foregroundStyle(DashboardTheme.textTertiary)
                        }
                    }

                    // Notes
                    FormSection("Notes") {
                        TextEditor(text: $viewModel.notes)
                            .frame(minHeight: 60)
                            .foregroundStyle(DashboardTheme.textPrimary)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(DashboardTheme.inputFill)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(DashboardTheme.inputFill, lineWidth: 0.5)
                            )
                    }
                }
                .padding(DashboardTheme.contentPadding)
            }
        }
        .background(DashboardTheme.background)
        .frame(minWidth: 480, minHeight: 700)
        .onAppear {
            focusedField = .name
        }
    }

    // MARK: - DNS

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
}

// MARK: - FormSection (dashboard styled)

private struct FormSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .tracking(1.2)
                .foregroundStyle(DashboardTheme.textTertiary)

            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dashboardCard()
        }
    }
}

// MARK: - ProxyGroupBox (dashboard styled)

private struct ProxyGroupBox<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(DashboardTheme.textSecondary)
            content
        }
        .padding(12)
        .background(DashboardTheme.hoverFill)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(DashboardTheme.subtleBorder, lineWidth: 0.5)
        )
    }
}

// MARK: - ValidatedField

struct ValidatedField: View {
    let label: String
    @Binding var text: String
    let error: String?
    let placeholder: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .frame(width: 180, alignment: .leading)
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(error != nil ? DashboardTheme.destructive : DashboardTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background {
                        if colorScheme == .dark {
                            RoundedRectangle(cornerRadius: DashboardTheme.inputRadius)
                                .fill(.ultraThinMaterial)
                        } else {
                            RoundedRectangle(cornerRadius: DashboardTheme.inputRadius)
                                .fill(Color.white.opacity(0.9))
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: DashboardTheme.inputRadius)
                            .strokeBorder(
                                error != nil ? DashboardTheme.destructive.opacity(0.6) : DashboardTheme.subtleBorder,
                                lineWidth: 0.5
                            )
                    )
            }
            if let err = error {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.destructive)
                    .padding(.leading, 190)
            }
        }
    }
}

// MARK: - IconPicker

struct IconPicker: View {
    @Binding var selected: String
    var color: ProfileColor = .blue
    @State private var showPicker = false

    private let icons = [
        "network", "wifi", "cable.connector", "bolt.horizontal",
        "building.2", "house", "airplane", "briefcase",
        "lock.shield", "globe", "server.rack", "point.3.connected.trianglepath.dotted"
    ]

    var body: some View {
        Button {
            showPicker.toggle()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(color.color.opacity(0.15))
                    .frame(width: 36, height: 36)
                Image(systemName: selected)
                    .foregroundStyle(color.color)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Changer l’icône : \(selected)")
        .popover(isPresented: $showPicker) {
            LazyVGrid(columns: Array(repeating: .init(.fixed(40)), count: 4), spacing: 8) {
                ForEach(icons, id: \.self) { icon in
                    Button {
                        selected = icon
                        showPicker = false
                    } label: {
                        Image(systemName: icon)
                            .foregroundStyle(selected == icon ? color.color : DashboardTheme.textSecondary)
                            .frame(width: 36, height: 36)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(selected == icon ? color.color.opacity(0.2) : DashboardTheme.surfaceLight)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Icône \(icon)")
                }
            }
            .padding()
            .background(DashboardTheme.surfaceBase)
        }
    }
}

// MARK: - ColorSwatchPicker

struct ColorSwatchPicker: View {
    @Binding var selected: String

    var body: some View {
        LazyVGrid(columns: Array(repeating: .init(.fixed(24)), count: 11), spacing: 8) {
            ForEach(ProfileColor.allCases) { pc in
                Button {
                    selected = pc.rawValue
                } label: {
                    ZStack {
                        Circle()
                            .fill(pc.color)
                            .frame(width: 20, height: 20)
                        if selected == pc.rawValue {
                            Circle()
                                .strokeBorder(Color.white, lineWidth: 2)
                                .frame(width: 20, height: 20)
                            Circle()
                                .strokeBorder(pc.color, lineWidth: 2)
                                .frame(width: 26, height: 26)
                        }
                    }
                    .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help(pc.label)
                .accessibilityLabel(pc.label)
            }
        }
    }
}

// MARK: - Preview

#Preview {
    ProfileFormView(
        viewModel: ProfileFormViewModel(),
        onSave: { _ in },
        onCancel: {}
    )
    .environmentObject(NetworkService())
}
