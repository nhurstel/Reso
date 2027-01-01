import SwiftUI

// MARK: - LANScannerView
// Devices on the local network and Wake-on-LAN.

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
            TabLinks(label: String(localized: "Content shown"), options: Tab.allCases, selection: $tab) { tab in
                switch tab {
                case .hosts:     return String(localized: "Devices found: \(vm.reachableCount)")
                case .wakeOnLAN: return String(localized: "Wake-on-LAN: \(wolStore.devices.count)")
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
                Button("Dismiss") { vm.errorMessage = nil }.buttonStyle(.framed)
            }
        }
        if let error = vm.wolError {
            NoticeBar(level: .critical, title: error) {
                Button("Dismiss") { vm.wolError = nil }.buttonStyle(.framed)
            }
        }
        if vm.isSubnetTooLarge {
            NoticeBar(
                level: .alert,
                title: String(localized: "Subnet too large: \(vm.subnetRangeDisplay)"),
                message: String(localized: "Scan limit: /22, or 1,022 addresses. Select another interface.")) {}
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(String(localized: "Local Network")) {
                Text("Address of this Mac: ") + Text(vm.subnetRangeDisplay).font(DashboardTheme.dataFont)
            }
            HStack(alignment: .fieldLine, spacing: 14) {
                SelectMenu(
                    label: String(localized: "Interface"),
                    options: vm.activeInterfaces.isEmpty ? [nil] : vm.activeInterfaces.map(\.bsdName),
                    selection: Binding(
                        get: { vm.selectedInterface?.bsdName }, set: { vm.selectedInterfaceName = $0 }),
                    title: interfaceTitle)
                .disabled(vm.isScanning)
                HStack(spacing: 10) {
                    ActionButton(String(localized: "Scan Network"), isBusy: vm.isScanning, action: vm.startScan)
                        .buttonStyle(.prominent)
                        .disabled(!vm.isScanning && (vm.selectedInterface == nil || vm.isSubnetTooLarge))
                    if vm.isScanning {
                        Button("Stop Scan", action: vm.stopScan)
                            .buttonStyle(.framed)
                            .keyboardShortcut(.cancelAction)
                    }
                }
                Text(progress).monospacedDigit().padding(.bottom, 7)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DashboardTheme.margin)
            ProgressLine(label: String(localized: "Scan progress"), value: vm.scanProgress)
                .opacity(vm.isScanning ? 1 : 0)
                .accessibilityHidden(!vm.isScanning)
                .padding(.horizontal, DashboardTheme.margin)
                .padding(.top, 12)
        }
    }

    private var progress: String {
        if vm.isScanning { return String(localized: "Scan: \(vm.scannedCount) of \(vm.totalCount) addresses") }
        if vm.scanDuration > 0 { return String(localized: "Scan finished in \(vm.durationDisplay)") }
        return String(localized: "Detection with ping, ARP, reverse DNS and Bonjour")
    }

    private func interfaceTitle(_ name: String?) -> String {
        guard let name else { return String(localized: "No active interface") }
        return vm.activeInterfaces.first { $0.bsdName == name }?.displayName ?? name
    }

    // MARK: - Table

    private static let addressColumn = Column(width: 122)
    private static let nameColumn = Column()
    private static let macColumn = Column(width: 140)
    private static let latencyColumn = Column(width: 78, alignment: .trailing)
    private static let serviceColumn = Column(width: 130)

    @ViewBuilder
    private var hosts: some View {
        TableHeader {
            sortHeader(String(localized: "IP address"), .byIP).column(Self.addressColumn)
            sortHeader(String(localized: "Host name"), .byHostname).column(Self.nameColumn)
            Text("MAC address").column(Self.macColumn)
            sortHeader(String(localized: "Latency"), .byResponseTime).column(Self.latencyColumn)
            Text("Services").column(Self.serviceColumn)
        }
        if vm.sortedHosts.isEmpty {
            EmptyState(
                message: vm.isScanning ? String(localized: "Scan in progress") : String(localized: "No device found"),
                detail: vm.isScanning ? nil : String(localized: "Select an interface, then scan the network."))
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    // Content built here: `LANHost` only compares IP addresses, so a row view
                    // receiving the host would not be updated when its name is discovered.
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

    /// Actions of the selected row, reachable without the context menu.
    private func actionBar(_ host: LANHost) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rule()
            VStack(alignment: .leading, spacing: 8) {
                Text("Selected device: \(host.displayName)").lineLimit(1)
                HStack(spacing: 10) {
                    Button("Scan Ports…") { portScanTarget = host }
                    if host.macAddress != nil {
                        Button("Wake Device") { vm.wakeHost(host) }
                            .help("Send a Wake-on-LAN packet")
                        Button("Save Device") { vm.saveAsWoLDevice(host) }
                            .help("Add the device to the Wake-on-LAN list")
                    }
                    Button("Copy Details") { information(host).copyToPasteboard() }
                }
                .buttonStyle(.framed)
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private func actions(_ host: LANHost) -> some View {
        Button("Scan Ports…") { portScanTarget = host }
        if host.macAddress != nil {
            Button("Wake Device") { vm.wakeHost(host) }
            Button("Save Device") { vm.saveAsWoLDevice(host) }
        }
        Divider()
        Button("Copy IP Address") { host.ipAddress.copyToPasteboard() }
        if host.macAddress != nil { Button("Copy MAC Address") { host.macDisplay.copyToPasteboard() } }
        if let name = host.hostname { Button("Copy Host Name") { name.copyToPasteboard() } }
        Button("Copy Details") { information(host).copyToPasteboard() }
    }

    private func information(_ host: LANHost) -> String {
        [
            String(localized: "IP address: \(host.ipAddress)"),
            host.hostname.map { String(localized: "Host name: \($0)") },
            host.macAddress == nil ? nil : String(localized: "MAC address: \(host.macDisplay)"),
            host.responseTime == nil ? nil : String(localized: "Latency: \(host.responseTimeDisplay)"),
            host.bonjourServices.isEmpty ? nil : String(localized: "Services: \(host.bonjourServices.joined(separator: ", "))")
        ]
        .compactMap { $0 }
        .joined(separator: "\n")
    }
}

// MARK: - Bonjour services

enum BonjourService {
    static func label(_ type: String) -> String {
        switch type {
        case "_http._tcp":                 return "HTTP"
        case "_ssh._tcp":                  return "SSH"
        case "_smb._tcp":                  return "SMB"
        case "_printer._tcp":              return String(localized: "Printing")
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

// MARK: - Wake-on-LAN devices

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
                Text("Device").column(Self.nameColumn)
                Text("IP address").column(Self.addressColumn)
                Text("MAC address").column(Self.macColumn)
                Text("Last wake").column(Self.wakeColumn)
                Text("Actions").column(Self.actionColumn)
            }
            if wolStore.devices.isEmpty {
                EmptyState(
                    message: String(localized: "No saved device"),
                    detail: String(localized: "Select a detected device, then save it."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(wolStore.devices, content: row)
                    }
                }
            }
        }
        .confirmationDialog(
            "Delete “\(deviceToDelete?.name ?? "")”",
            isPresented: Binding(get: { deviceToDelete != nil }, set: { if !$0 { deviceToDelete = nil } }),
            titleVisibility: .visible,
            presenting: deviceToDelete
        ) { device in
            Button("Delete Device", role: .destructive) { wolStore.delete(device) }
            Button("Keep Device", role: .cancel) {}
        } message: { _ in
            Text("Its addresses will be permanently removed from the Wake-on-LAN list.")
        }
    }

    private func row(_ device: WoLDevice) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(device.name).column(Self.nameColumn)
            MonoText(device.ipAddress ?? Measure.absent).column(Self.addressColumn)
            MonoText(device.macDisplay).column(Self.macColumn)
            Text(device.lastWakeDisplay).monospacedDigit().column(Self.wakeColumn)
            HStack(spacing: 8) {
                Button("Wake") { vm.wakeDevice(device) }
                    .help("Wake the device “\(device.name)”")
                    .accessibilityLabel("Wake the device \(device.name)")
                Button("Delete…") { deviceToDelete = device }
                    .help("Delete the device “\(device.name)”")
                    .accessibilityLabel("Delete the device \(device.name)")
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
