import SwiftUI

// MARK: - DiagnosticView
// Ping, traceroute, résolution DNS, adresse IP publique et débit.

struct DiagnosticView: View {
    @StateObject private var vm: DiagnosticViewModel

    init(viewModel: @autoclosure @escaping () -> DiagnosticViewModel) {
        _vm = StateObject(wrappedValue: viewModel())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader("Diagnostic")
            TabLinks(
                label: "Outils de diagnostic", options: DiagnosticViewModel.DiagnosticTab.allCases,
                selection: $vm.selectedTab, title: \.rawValue)
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.bottom, 12)
            Rule()

            switch vm.selectedTab {
            case .ping:       PingView(vm: vm)
            case .traceroute: TracerouteView(vm: vm)
            case .dns:        DNSLookupView(vm: vm)
            case .externalIP: ExternalIPView(vm: vm)
            case .speedTest:  SpeedTestView()
            }
        }
    }
}

// MARK: - Mise en page commune

/// Une phrase, les paramètres et l'action, puis le résultat sur toute la hauteur restante.
struct DiagnosticPage<Controls: View, Result: View>: View {
    let summary: String
    @ViewBuilder let controls: Controls
    @ViewBuilder let result: Result

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text(summary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: DashboardTheme.textWidth, alignment: .leading)
                HStack(alignment: .fieldLine, spacing: 14) { controls }
            }
            .padding(DashboardTheme.margin)
            Rule()
            result.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// Action longue : le bouton affiche les graduations, un second bouton permet de l'arrêter.
struct RunButton: View {
    let title: String
    let stopTitle: String
    let isRunning: Bool
    var isDisabled = false
    let start: () -> Void
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ActionButton(title, isBusy: isRunning, action: start)
                .buttonStyle(.prominent)
                .disabled(isDisabled && !isRunning)
            if isRunning {
                Button(stopTitle, action: stop)
                    .buttonStyle(.framed)
                    .keyboardShortcut(.cancelAction)
            }
        }
    }
}

/// Sortie brute d'une commande. Suit la dernière ligne.
struct CommandOutput: View {
    let lines: [String]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            StatusSymbol(level: .alert).opacity(Self.isFailure(line) ? 1 : 0)
                            Text(line)
                                .bold(Self.isFailure(line))
                                .textSelection(.enabled)
                        }
                        .id(index)
                    }
                }
                .font(DashboardTheme.dataFont)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DashboardTheme.margin)
            }
            .onChange(of: lines.count) { count in
                if count > 0 { proxy.scrollTo(count - 1, anchor: .bottom) }
            }
        }
    }

    static func isFailure(_ line: String) -> Bool {
        line.contains("timeout") || line.contains("Unreachable")
    }
}

extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespaces).isEmpty }
}

// MARK: - Ping

private struct PingView: View {
    @ObservedObject var vm: DiagnosticViewModel

    var body: some View {
        DiagnosticPage(summary: "Envoie des paquets ICMP à un hôte, puis mesure la latence et les pertes.") {
            TextInput(
                label: "Nom d’hôte ou adresse IP", text: $vm.pingHost, example: "example.com",
                error: vm.pingError, isData: true, onSubmit: vm.startPing)
            Stepper("Paquets : \(vm.pingCount)", value: $vm.pingCount, in: 1...100)
                .fixedSize()
                .help("De 1 à 100 paquets")
            RunButton(
                title: "Ping", stopTitle: "Arrêter", isRunning: vm.isPinging,
                isDisabled: vm.pingHost.isBlank, start: vm.startPing, stop: vm.stopPing)
        } result: {
            if vm.pingOutput.isEmpty {
                EmptyState(
                    message: vm.isPinging ? "Ping en cours" : "Aucune mesure",
                    detail: vm.isPinging ? nil : "Saisir un hôte, puis lancer le ping.")
            } else {
                CommandOutput(lines: vm.pingOutput)
            }
        }
    }
}

// MARK: - Résolution DNS

private struct DNSLookupView: View {
    @ObservedObject var vm: DiagnosticViewModel

    private static let recordTypes: [(type: String, meaning: String)] = [
        ("A", "Adresse IPv4 du domaine"),
        ("AAAA", "Adresse IPv6 du domaine"),
        ("MX", "Serveurs de messagerie"),
        ("NS", "Serveurs DNS faisant autorité"),
        ("TXT", "Texte libre (SPF, DKIM…)"),
        ("CNAME", "Alias vers un autre domaine"),
        ("SOA", "Autorité de la zone DNS"),
        ("PTR", "Nom associé à une adresse IP")
    ]

    var body: some View {
        DiagnosticPage(summary: "Demande aux serveurs DNS les informations d’un nom de domaine.") {
            TextInput(
                label: "Nom de domaine", text: $vm.dnsHost, example: "example.com",
                error: vm.dnsHostError, isData: true, onSubmit: vm.performDNSLookup)
            SelectMenu(
                label: "Type d’enregistrement", options: DiagnosticViewModel.recordTypes,
                selection: $vm.dnsRecordType, title: { $0 })
            ActionButton("Lancer la résolution", isBusy: vm.isLookingUp, action: vm.performDNSLookup)
                .buttonStyle(.prominent)
                .disabled(vm.dnsHost.isBlank)
        } result: {
            ScrollView {
                VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) {
                    if let failure = vm.dnsFailure {
                        ErrorText(failure)
                    } else if let result = vm.dnsResult {
                        DataSection("Résultat, type \(vm.dnsRecordType)") {
                            Group {
                                if result.isEmpty {
                                    StatusLabel(.empty, "Aucun enregistrement de ce type")
                                } else {
                                    MonoText(result)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                        }
                    }
                    DataSection("Types d’enregistrement") {
                        ForEach(Self.recordTypes, id: \.type) { record in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(record.type).font(DashboardTheme.dataFont).frame(width: 60, alignment: .leading)
                                Text(record.meaning)
                            }
                            .frame(minHeight: 22)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .padding(DashboardTheme.margin)
            }
        }
    }
}

// MARK: - Adresse IP publique

private struct ExternalIPView: View {
    @ObservedObject var vm: DiagnosticViewModel

    var body: some View {
        DiagnosticPage(summary: "Adresse IP visible depuis Internet, fournie par le service api.ipify.org.") {
            ActionButton("Afficher l’adresse publique", isBusy: vm.isFetchingIP, action: vm.fetchExternalIP)
                .buttonStyle(.prominent)
        } result: {
            if let error = vm.externalIPError {
                ErrorText(error).padding(DashboardTheme.margin)
            } else if vm.externalIP.isEmpty {
                EmptyState(
                    message: "Aucune adresse reçue",
                    detail: "La demande transmet l’adresse publique du Mac à api.ipify.org.")
            } else {
                VStack(alignment: .leading, spacing: DashboardTheme.titleSpacing) {
                    Text(vm.externalIP)
                        .font(.custom("Menlo", fixedSize: 18).bold())
                        .textSelection(.enabled)
                    if let date = vm.externalIPDate { Text("Reçue à \(Measure.time(date))").caption() }
                    Button("Copier l’adresse") { vm.externalIP.copyToPasteboard() }
                        .buttonStyle(.framed)
                }
                .padding(DashboardTheme.margin)
            }
        }
    }
}

// MARK: - Preview

#Preview {
    DiagnosticView(viewModel: DiagnosticViewModel())
        .appSurface()
        .frame(width: 780, height: 600)
}
