import SwiftUI

// MARK: - LANScannerView
// Découverte des hôtes sur le réseau local

struct LANScannerView: View {
    @EnvironmentObject var networkService: NetworkService
    @EnvironmentObject var wolStore: WoLStore
    @StateObject private var vm: LANScannerViewModel

    init(networkService: NetworkService, wolStore: WoLStore) {
        _vm = StateObject(wrappedValue: LANScannerViewModel(networkService: networkService, wolStore: wolStore))
    }

    var body: some View {
        VStack(spacing: 0) {
            // Barre de contrôle
            ScannerControlBar(vm: vm)

            DashboardDivider()

            // Statistiques + progression
            ScannerStatsBar(vm: vm)

            DashboardDivider()

            // WoL message feedback
            if let msg = vm.wolMessage {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.fill")
                        .foregroundStyle(DashboardTheme.accentText)
                    Text(msg)
                        .font(.callout)
                        .foregroundStyle(DashboardTheme.textPrimary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .glassCard(padding: 8, cornerRadius: 10)
                .padding(.horizontal, DashboardTheme.contentPadding)
                .padding(.vertical, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Appareils WoL sauvegardés
            if !vm.wolStore.devices.isEmpty {
                WoLSavedDevicesSection(vm: vm)
                DashboardDivider()
            }

            // Résultats ou état vide
            if vm.hosts.isEmpty && !vm.isScanning {
                ScannerEmptyState()
            } else {
                ScannerResultsList(vm: vm)
            }
        }
        .background(DashboardTheme.background)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.3), value: vm.wolMessage)
        .onChange(of: vm.wolMessage) { newValue in
            guard let msg = newValue, !msg.isEmpty else { return }
            NSAccessibility.post(
                element: NSApp as AnyObject,
                notification: .announcementRequested,
                userInfo: [
                    NSAccessibility.NotificationUserInfoKey.announcement: msg,
                    NSAccessibility.NotificationUserInfoKey.priority: NSAccessibilityPriorityLevel.high.rawValue
                ]
            )
        }
        .alert("Réseau local", isPresented: Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )) {
            Button("OK") { vm.errorMessage = nil }
        } message: {
            Text(vm.errorMessage ?? "")
        }
    }
}

// MARK: - Barre de contrôle

struct ScannerControlBar: View {
    @ObservedObject var vm: LANScannerViewModel

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Text("Réseau local")
                    .font(.title3.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)
                    .fixedSize()

                Spacer()

                // Sélecteur d'interface
                Picker("Interface", selection: $vm.selectedInterfaceName) {
                    Text("Interface principale").tag(nil as String?)
                    ForEach(vm.activeInterfaces) { iface in
                        Label(iface.displayName, systemImage: iface.type.icon)
                            .tag(iface.bsdName as String?)
                    }
                }
                .frame(width: 240)
                .help("Interface utilisée pour l’analyse")

                // Tri
                Picker("Tri", selection: $vm.sortOrder) {
                    ForEach(LANScannerViewModel.SortOrder.allCases) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                .frame(width: 160)
                .help("Ordre de tri des résultats")
                .accessibilityLabel("Ordre de tri des équipements")

                // Bouton scan
                if vm.isScanning {
                    Button("Arrêter") { vm.stopScan() }
                        .buttonStyle(DashboardDestructiveButtonStyle())
                        .help("Arrêter l’analyse")
                } else {
                    Button {
                        vm.startScan()
                    } label: {
                        Label("Analyser", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .buttonStyle(DashboardPrimaryButtonStyle())
                    .fixedSize()
                    .disabled(vm.selectedInterface == nil)
                    .help("Analyser le réseau local")
                }
            }

            // Description ou avertissement sous-réseau trop large
            if vm.isSubnetTooLarge {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.destructive)
                    Text("Sous-réseau \(vm.subnetRangeDisplay) trop étendu. Limite de l’analyse : /22, soit 1 024 adresses.")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textSecondary)
                    Spacer()
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.accentText)
                    Text("Détection des équipements du réseau local par ping, ARP, résolution DNS inverse et Bonjour.")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textSecondary)
                    Spacer()
                    if !vm.subnetRangeDisplay.isEmpty {
                        MonoText(text: vm.subnetRangeDisplay, color: DashboardTheme.textTertiary, size: 11)
                            .fixedSize()
                    }
                }
            }
        }
        .padding(.horizontal, DashboardTheme.contentPadding)
        .padding(.vertical, 12)
    }
}

// MARK: - Barre de statistiques + progression

struct ScannerStatsBar: View {
    @ObservedObject var vm: LANScannerViewModel

    var body: some View {
        VStack(spacing: 6) {
            if vm.isScanning {
                ProgressView(value: vm.scanProgress)
                    .progressViewStyle(.linear)
                    .tint(DashboardTheme.accent)
            }

            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "desktopcomputer")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.accentText)
                    Text("Équipements détectés : \(vm.reachableCount)")
                        .font(.callout)
                        .foregroundStyle(DashboardTheme.textSecondary)
                }

                Spacer()

                if vm.isScanning {
                    MonoText(
                        text: "Analyse : \(vm.scannedCount) sur \(vm.totalCount)",
                        color: DashboardTheme.textSecondary,
                        size: 11
                    )
                }

                if vm.scanDuration > 0 {
                    MonoText(text: vm.durationDisplay, color: DashboardTheme.textTertiary, size: 11)
                }
            }
        }
        .padding(.horizontal, DashboardTheme.contentPadding)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }
}

// MARK: - État vide

struct ScannerEmptyState: View {
    var body: some View {
        PlaceholderView(
            title: "Aucun équipement détecté",
            icon: "antenna.radiowaves.left.and.right",
            description: "Sélectionner une interface, puis lancer l’analyse."
        )
    }
}

// MARK: - Liste de résultats

struct ScannerResultsList: View {
    @ObservedObject var vm: LANScannerViewModel

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 1) {
                // En-tête de colonnes
                ScannerListHeader()

                ForEach(vm.sortedHosts) { host in
                    LANHostRow(
                        host: host,
                        onWake: { vm.wakeHost(host) },
                        onSaveWoL: { vm.saveAsWoLDevice(host) }
                    )
                }

                // Indicateur pendant le scan
                if vm.isScanning && vm.hosts.isEmpty {
                    HStack {
                        ProgressView()
                            .scaleEffect(0.7)
                            .tint(DashboardTheme.accent)
                        Text("Analyse en cours…")
                            .font(.callout)
                            .foregroundStyle(DashboardTheme.textSecondary)
                    }
                    .padding(.vertical, 20)
                }
            }
            .padding()
        }
    }
}

// MARK: - En-tête de liste

struct ScannerListHeader: View {
    var body: some View {
        HStack(spacing: 0) {
            Text("")
                .frame(width: 24)
            Text("Adresse IP")
                .frame(width: 140, alignment: .leading)
            Text("Nom d’hôte")
                .frame(minWidth: 160, alignment: .leading)
            Text("Adresse MAC")
                .frame(width: 150, alignment: .leading)
            Text("Latence")
                .frame(width: 80, alignment: .trailing)
            Text("Services")
                .frame(minWidth: 100, alignment: .leading)
                .padding(.leading, 8)
        }
        .font(.caption.bold())
        .foregroundStyle(DashboardTheme.textTertiary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(DashboardTheme.hoverFill.opacity(0.5))
    }
}

// MARK: - Ligne d'hôte

struct LANHostRow: View {
    let host: LANHost
    var onWake: (() -> Void)?
    var onSaveWoL: (() -> Void)?
    @State private var isHovered = false
    @State private var showPortScanner = false

    var body: some View {
        HStack(spacing: 0) {
            // Status dot
            StatusDot(color: host.isReachable ? DashboardTheme.success : DashboardTheme.destructive, isActive: host.isReachable, size: 8)
                .frame(width: 24)

            // IP
            MonoText(text: host.ipAddress, size: 13)
                .frame(width: 140, alignment: .leading)

            // Hostname
            Text(host.hostname ?? "—")
                .foregroundStyle(host.hostname != nil ? DashboardTheme.textPrimary : DashboardTheme.textTertiary)
                .frame(minWidth: 160, alignment: .leading)
                .lineLimit(1)
                .textSelection(.enabled)

            // MAC
            MonoText(
                text: host.macDisplay,
                color: host.macAddress != nil ? DashboardTheme.textSecondary : DashboardTheme.textTertiary,
                size: 11
            )
            .frame(width: 150, alignment: .leading)

            // RTT
            MonoText(
                text: host.responseTimeDisplay,
                color: rttColor,
                size: 11
            )
            .frame(width: 80, alignment: .trailing)

            // Services Bonjour
            if host.bonjourServices.isEmpty {
                Text("—")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textTertiary)
                    .frame(minWidth: 100, alignment: .leading)
                    .padding(.leading, 8)
            } else {
                HStack(spacing: 4) {
                    ForEach(host.bonjourServices, id: \.self) { service in
                        PillBadge(text: serviceLabel(service), color: DashboardTheme.accent)
                    }
                }
                .frame(minWidth: 100, alignment: .leading)
                .padding(.leading, 8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isHovered ? DashboardTheme.hoverFill : .clear)
        )
        .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Copier l’adresse IP") {
                host.ipAddress.copyToPasteboard()
            }
            if let mac = host.macAddress {
                Button("Copier l’adresse MAC") {
                    mac.copyToPasteboard()
                }
            }
            if let hostname = host.hostname {
                Button("Copier le nom d’hôte") {
                    hostname.copyToPasteboard()
                }
            }
            if host.macAddress != nil {
                Divider()
                Button {
                    onWake?()
                } label: {
                    Label("Réveiller (Wake-on-LAN)", systemImage: "bolt.fill")
                }
                Button {
                    onSaveWoL?()
                } label: {
                    Label("Enregistrer pour Wake-on-LAN", systemImage: "heart")
                }
            }
            Divider()
            Button("Copier toutes les informations") {
                let info = [
                    "Adresse IP : \(host.ipAddress)",
                    host.hostname.map { "Nom d’hôte : \($0)" },
                    host.macAddress.map { "Adresse MAC : \($0)" },
                    host.responseTime.map { "Latence : \(String(format: "%.1f", $0)) ms" },
                    host.bonjourServices.isEmpty ? nil : "Services : \(host.bonjourServices.joined(separator: ", "))"
                ].compactMap { $0 }.joined(separator: "\n")

                info.copyToPasteboard()
            }
            Divider()
            Button {
                showPortScanner = true
            } label: {
                Label("Analyser les ports", systemImage: "checkerboard.shield")
            }
        }
        .sheet(isPresented: $showPortScanner) {
            PortScannerSheet(host: host)
        }
    }

    private var rttColor: Color {
        guard let ms = host.responseTime else { return DashboardTheme.textTertiary }
        if ms < 5 { return DashboardTheme.success }
        if ms < 50 { return DashboardTheme.warning }
        return DashboardTheme.destructive
    }

    private func serviceLabel(_ type: String) -> String {
        switch type {
        case "_http._tcp":     return "HTTP"
        case "_ssh._tcp":      return "SSH"
        case "_smb._tcp":      return "SMB"
        case "_printer._tcp":  return "Impression"
        case "_ipp._tcp":      return "IPP"
        case "_airplay._tcp":  return "AirPlay"
        case "_raop._tcp":     return "AirPlay"
        case "_homekit._tcp":  return "HomeKit"
        default:
            return type.components(separatedBy: ".").first?
                .replacingOccurrences(of: "_", with: "")
                .uppercased() ?? type
        }
    }
}

// MARK: - WoL Saved Devices

struct WoLSavedDevicesSection: View {
    @ObservedObject var vm: LANScannerViewModel
    @State private var isExpanded = true

    var body: some View {
        VStack(spacing: 0) {
            // Header
            Button {
                withAnimation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.3)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.fill")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.accentText)
                    Text("Équipements enregistrés")
                        .font(.caption.bold())
                        .foregroundStyle(DashboardTheme.textSecondary)
                    PillBadge(text: "\(vm.wolStore.devices.count)")
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
                .padding(.horizontal, DashboardTheme.contentPadding)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)

            if isExpanded {
                ForEach(vm.wolStore.devices) { device in
                    WoLDeviceRow(device: device, vm: vm)
                }
            }
        }
        .background(DashboardTheme.surfaceBase.opacity(0.3))
    }
}

struct WoLDeviceRow: View {
    let device: WoLDevice
    @ObservedObject var vm: LANScannerViewModel
    @State private var isHovered = false
    @State private var confirmsDeletion = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "desktopcomputer")
                .font(.caption)
                .foregroundStyle(DashboardTheme.textSecondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(DashboardTheme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    MonoText(text: device.macDisplay, color: DashboardTheme.textTertiary, size: 10)
                    if let ip = device.ipAddress {
                        MonoText(text: ip, color: DashboardTheme.textTertiary, size: 10)
                    }
                    Text("· \(device.lastWakeDisplay)")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
            }

            Spacer()

            // Toujours visibles : au survol seulement, elles étaient hors d'atteinte du clavier et de VoiceOver.
            Button {
                vm.wakeDevice(device)
            } label: {
                Image(systemName: "bolt.fill")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.onAccent)
                    .padding(6)
                    .background(DashboardTheme.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .help("Envoyer un paquet Wake-on-LAN")
            .accessibilityLabel("Réveiller \(device.name)")

            Button {
                confirmsDeletion = true
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.destructive)
                    .padding(6)
            }
            .buttonStyle(.plain)
            .help("Supprimer cet équipement")
            .accessibilityLabel("Supprimer \(device.name)")
            .confirmationDialog("Supprimer \(device.name) ?", isPresented: $confirmsDeletion) {
                Button("Supprimer", role: .destructive) { vm.wolStore.delete(device) }
                Button("Annuler", role: .cancel) {}
            }
        }
        .padding(.horizontal, DashboardTheme.contentPadding)
        .padding(.vertical, 6)
        .background(isHovered ? DashboardTheme.hoverFill : .clear)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Preview

#Preview {
    let ns = NetworkService()
    let ws = WoLStore(storage: .ephemeral())
    LANScannerView(networkService: ns, wolStore: ws)
        .environmentObject(ns)
        .environmentObject(ws)
        .frame(width: 900, height: 500)
}
