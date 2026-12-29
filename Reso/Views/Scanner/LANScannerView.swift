import SwiftUI

// MARK: - LANScannerView
// Équipements présents sur le réseau local et Wake-on-LAN.

struct LANScannerView: View {
    private enum Tab: CaseIterable { case hosts, wakeOnLAN }

    @EnvironmentObject var wolStore: WoLStore
    @StateObject private var vm: LANScannerViewModel
    @State private var tab = Tab.hosts
    @State private var selectedAddress: String?
    @State private var portScanTarget: LANHost?
    @FocusState private var isListFocused: Bool

    init(networkService: NetworkService, wolStore: WoLStore) {
        _vm = StateObject(wrappedValue: LANScannerViewModel(networkService: networkService, wolStore: wolStore))
    }

    private var selectedHost: LANHost? { vm.sortedHosts.first { $0.ipAddress == selectedAddress } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            messages
            header
            TabLinks(label: "Contenu affiché", options: Tab.allCases, selection: $tab) { tab in
                switch tab {
                case .hosts:     return "Équipements détectés : \(vm.reachableCount)"
                case .wakeOnLAN: return "Wake-on-LAN : \(wolStore.devices.count)"
                }
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.vertical, 12)

            switch tab {
            case .hosts:     hosts
            case .wakeOnLAN: WoLDeviceTable(vm: vm, wolStore: wolStore)
            }
            if let message = vm.wolMessage {
                NoticeBar(level: .normal, title: message) {}
                    .padding(.bottom, DashboardTheme.rowInset)
            }
        }
        .onChange(of: vm.wolMessage) { Announcement.post($0 ?? "") }
        .onChange(of: vm.wolError) { Announcement.post($0 ?? "") }
        .onChange(of: vm.errorMessage) { Announcement.post($0 ?? "") }
        .sheet(item: $portScanTarget) { PortScannerSheet(host: $0) }
    }

    // MARK: - Messages

    @ViewBuilder
    private var messages: some View {
        if let error = vm.errorMessage {
            NoticeBar(level: .critical, title: error) {
                Button("Fermer le message") { vm.errorMessage = nil }.buttonStyle(.framed)
            }
        }
        if let error = vm.wolError {
            NoticeBar(level: .critical, title: error) {
                Button("Fermer le message") { vm.wolError = nil }.buttonStyle(.framed)
            }
        }
        if vm.isSubnetTooLarge {
            NoticeBar(
                level: .alert,
                title: "Sous-réseau trop étendu : \(vm.subnetRangeDisplay)",
                message: "Limite de l’analyse : /22, soit 1 022 adresses. Sélectionner une autre interface.") {}
        }
    }

    // MARK: - En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader("Réseau local") {
                Text("Adresse du Mac : ") + Text(vm.subnetRangeDisplay).font(DashboardTheme.dataFont)
            }
            HStack(alignment: .fieldLine, spacing: 14) {
                SelectMenu(
                    label: "Interface",
                    options: vm.activeInterfaces.isEmpty ? [nil] : vm.activeInterfaces.map(\.bsdName),
                    selection: Binding(
                        get: { vm.selectedInterface?.bsdName }, set: { vm.selectedInterfaceName = $0 }),
                    title: interfaceTitle)
                .disabled(vm.isScanning)
                RunButton(
                    title: "Analyser le réseau", stopTitle: "Arrêter l’analyse", isRunning: vm.isScanning,
                    isDisabled: vm.selectedInterface == nil || vm.isSubnetTooLarge,
                    start: vm.startScan, stop: vm.stopScan)
                Text(progress).monospacedDigit().padding(.bottom, 7)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DashboardTheme.margin)
            ProgressLine(label: "Avancement de l’analyse", value: vm.scanProgress)
                .opacity(vm.isScanning ? 1 : 0)
                .accessibilityHidden(!vm.isScanning)
                .padding(.horizontal, DashboardTheme.margin)
                .padding(.top, 12)
        }
    }

    private var progress: String {
        if vm.isScanning { return "Analyse : \(vm.scannedCount) sur \(vm.totalCount) adresses" }
        if vm.scanDuration > 0 { return "Analyse terminée en \(vm.durationDisplay)" }
        return "Détection par ping, ARP, DNS inverse et Bonjour"
    }

    private func interfaceTitle(_ name: String?) -> String {
        guard let name else { return "Aucune interface active" }
        return vm.activeInterfaces.first { $0.bsdName == name }?.displayName ?? name
    }

    // MARK: - Tableau

    private static let addressColumn = Column(width: 122)
    private static let nameColumn = Column()
    private static let macColumn = Column(width: 140)
    private static let latencyColumn = Column(width: 78, alignment: .trailing)
    private static let serviceColumn = Column(width: 130)

    @ViewBuilder
    private var hosts: some View {
        TableHeader {
            sortHeader("Adresse IP", .byIP).column(Self.addressColumn)
            sortHeader("Nom d’hôte", .byHostname).column(Self.nameColumn)
            Text("Adresse MAC").column(Self.macColumn)
            sortHeader("Latence", .byResponseTime).column(Self.latencyColumn)
            Text("Services").column(Self.serviceColumn)
        }
        if vm.sortedHosts.isEmpty {
            EmptyState(
                message: vm.isScanning ? "Analyse en cours" : "Aucun équipement détecté",
                detail: vm.isScanning ? nil : "Sélectionner une interface, puis analyser le réseau.")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    // Contenu construit ici : `LANHost` compare les seules adresses IP, une vue de
                    // ligne recevant l'hôte ne serait pas actualisée quand son nom est découvert.
                    ForEach(vm.sortedHosts) { host in
                        Button {
                            selectedAddress = host.ipAddress
                            isListFocused = true
                        } label: {
                            cells(host)
                        }
                        .buttonStyle(RowButtonStyle(isSelected: host.ipAddress == selectedAddress))
                        .contextMenu { actions(host) }
                    }
                }
            }
            .arrowSelection(isFocused: $isListFocused) { offset in
                selectedAddress = vm.sortedHosts.map(\.ipAddress).neighbor(of: selectedAddress, offset: offset)
            }
            if let host = selectedHost { actionBar(host) }
        }
    }

    private func sortHeader(_ title: String, _ order: LANScannerViewModel.SortOrder) -> some View {
        SortHeader(title: title, isActive: vm.sortOrder == order) { vm.sortOrder = order }
    }

    private func cells(_ host: LANHost) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(host.ipAddress).font(DashboardTheme.dataFont).column(Self.addressColumn)
            Text(host.hostname ?? Measure.absent).column(Self.nameColumn)
            Text(host.macDisplay).font(DashboardTheme.dataFont).column(Self.macColumn)
            Text(host.responseTimeDisplay).monospacedDigit().column(Self.latencyColumn)
            Text(services(host)).column(Self.serviceColumn).help(services(host))
        }
        .accessibilityElement(children: .combine)
    }

    private func services(_ host: LANHost) -> String {
        var labels: [String] = []
        for label in host.bonjourServices.map(BonjourService.label) where !labels.contains(label) {
            labels.append(label)
        }
        return labels.isEmpty ? Measure.absent : labels.joined(separator: ", ")
    }

    // MARK: - Actions

    /// Actions de la ligne sélectionnée, atteignables sans menu contextuel.
    private func actionBar(_ host: LANHost) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rule()
            VStack(alignment: .leading, spacing: 8) {
                Text("Équipement sélectionné : \(host.displayName)").lineLimit(1)
                HStack(spacing: 10) {
                    Button("Analyser les ports…") { portScanTarget = host }
                    if host.macAddress != nil {
                        Button("Réveiller l’équipement") { vm.wakeHost(host) }
                            .help("Envoyer un paquet Wake-on-LAN")
                        Button("Enregistrer l’équipement") { vm.saveAsWoLDevice(host) }
                            .help("Ajouter l’équipement à la liste Wake-on-LAN")
                    }
                    Button("Copier les informations") { information(host).copyToPasteboard() }
                }
                .buttonStyle(.framed)
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private func actions(_ host: LANHost) -> some View {
        Button("Analyser les ports…") { portScanTarget = host }
        if host.macAddress != nil {
            Button("Réveiller l’équipement") { vm.wakeHost(host) }
            Button("Enregistrer l’équipement") { vm.saveAsWoLDevice(host) }
        }
        Divider()
        Button("Copier l’adresse IP") { host.ipAddress.copyToPasteboard() }
        if host.macAddress != nil { Button("Copier l’adresse MAC") { host.macDisplay.copyToPasteboard() } }
        if let name = host.hostname { Button("Copier le nom d’hôte") { name.copyToPasteboard() } }
        Button("Copier les informations") { information(host).copyToPasteboard() }
    }

    private func information(_ host: LANHost) -> String {
        [
            "Adresse IP : \(host.ipAddress)",
            host.hostname.map { "Nom d’hôte : \($0)" },
            host.macAddress == nil ? nil : "Adresse MAC : \(host.macDisplay)",
            host.responseTime == nil ? nil : "Latence : \(host.responseTimeDisplay)",
            host.bonjourServices.isEmpty ? nil : "Services : \(host.bonjourServices.joined(separator: ", "))"
        ]
        .compactMap { $0 }
        .joined(separator: "\n")
    }
}

// MARK: - Services Bonjour

enum BonjourService {
    static func label(_ type: String) -> String {
        switch type {
        case "_http._tcp":                 return "HTTP"
        case "_ssh._tcp":                  return "SSH"
        case "_smb._tcp":                  return "SMB"
        case "_printer._tcp":              return "Impression"
        case "_ipp._tcp":                  return "IPP"
        case "_airplay._tcp", "_raop._tcp": return "AirPlay"
        case "_homekit._tcp":              return "HomeKit"
        default:
            return type.components(separatedBy: ".").first?
                .replacingOccurrences(of: "_", with: "")
                .uppercased() ?? type
        }
    }
}

// MARK: - Équipements Wake-on-LAN

private struct WoLDeviceTable: View {
    @ObservedObject var vm: LANScannerViewModel
    @ObservedObject var wolStore: WoLStore
    @State private var deviceToDelete: WoLDevice?

    private static let nameColumn = Column()
    private static let macColumn = Column(width: 140)
    private static let addressColumn = Column(width: 122)
    private static let wakeColumn = Column(width: 120)
    private static let actionColumn = Column(width: 170, alignment: .trailing)

    var body: some View {
        VStack(spacing: 0) {
            TableHeader {
                Text("Équipement").column(Self.nameColumn)
                Text("Adresse IP").column(Self.addressColumn)
                Text("Adresse MAC").column(Self.macColumn)
                Text("Dernier réveil").column(Self.wakeColumn)
                Text("Actions").column(Self.actionColumn)
            }
            if wolStore.devices.isEmpty {
                EmptyState(
                    message: "Aucun équipement enregistré",
                    detail: "Sélectionner un équipement détecté, puis enregistrer l’équipement.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(wolStore.devices, content: row)
                    }
                }
            }
        }
        .confirmationDialog(
            "Suppression de « \(deviceToDelete?.name ?? "") »",
            isPresented: Binding(get: { deviceToDelete != nil }, set: { if !$0 { deviceToDelete = nil } }),
            titleVisibility: .visible,
            presenting: deviceToDelete
        ) { device in
            Button("Supprimer l’équipement", role: .destructive) { wolStore.delete(device) }
            Button("Conserver l’équipement", role: .cancel) {}
        } message: { _ in
            Text("Ses adresses seront supprimées définitivement de la liste Wake-on-LAN.")
        }
    }

    private func row(_ device: WoLDevice) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(device.name).column(Self.nameColumn)
            MonoText(device.ipAddress ?? Measure.absent).column(Self.addressColumn)
            MonoText(device.macDisplay).column(Self.macColumn)
            Text(device.lastWakeDisplay).monospacedDigit().column(Self.wakeColumn)
            HStack(spacing: 8) {
                Button("Réveiller") { vm.wakeDevice(device) }
                    .help("Réveiller l’équipement « \(device.name) »")
                    .accessibilityLabel("Réveiller l’équipement \(device.name)")
                Button("Supprimer…") { deviceToDelete = device }
                    .help("Supprimer l’équipement « \(device.name) »")
                    .accessibilityLabel("Supprimer l’équipement \(device.name)")
            }
            .buttonStyle(.compact)
            .column(Self.actionColumn)
        }
        .modifier(RowStyle())
    }
}

// MARK: - Preview

#Preview {
    let network = NetworkService()
    let store = WoLStore(storage: .ephemeral())
    return LANScannerView(networkService: network, wolStore: store)
        .environmentObject(store)
        .appSurface()
        .frame(width: 780, height: 500)
}
