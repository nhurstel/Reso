import SwiftUI

// MARK: - DiagnosticView
// Ping, traceroute, DNS lookup, public IP address and speed.

struct DiagnosticView: View {
    @StateObject private var vm: DiagnosticViewModel

    init(viewModel: @autoclosure @escaping () -> DiagnosticViewModel) {
        _vm = StateObject(wrappedValue: viewModel())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(String(localized: "Diagnostics"))
            TabLinks(
                label: String(localized: "Diagnostic tools"), options: DiagnosticViewModel.DiagnosticTab.allCases,
                selection: $vm.selectedTab, title: \.label)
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

// MARK: - Shared layout

/// One sentence, the parameters and the action, then the result over the remaining height.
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

/// Long action: the button shows the tick marks, a second button stops it.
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

/// Raw output of a command. Follows the last line.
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
        DiagnosticPage(summary: String(localized: "Sends ICMP packets to a host, then measures latency and packet loss.")) {
            TextInput(
                label: String(localized: "Host name or IP address"), text: $vm.pingHost, example: "example.com",
                error: vm.pingError, isData: true, onSubmit: vm.startPing)
            Stepper("Packets: \(vm.pingCount)", value: $vm.pingCount, in: 1...100)
                .fixedSize()
                .help("From 1 to 100 packets")
            RunButton(
                title: String(localized: "Ping"), stopTitle: String(localized: "Stop"), isRunning: vm.isPinging,
                isDisabled: vm.pingHost.isBlank, start: vm.startPing, stop: vm.stopPing)
        } result: {
            if vm.pingOutput.isEmpty {
                EmptyState(
                    message: vm.isPinging ? String(localized: "Ping in progress") : String(localized: "No measurement"),
                    detail: vm.isPinging ? nil : String(localized: "Enter a host, then start the ping."))
            } else {
                CommandOutput(lines: vm.pingOutput)
            }
        }
    }
}

// MARK: - DNS lookup

private struct DNSLookupView: View {
    @ObservedObject var vm: DiagnosticViewModel

    private static let recordTypes: [(type: String, meaning: String)] = [
        ("A", String(localized: "IPv4 address of the domain")),
        ("AAAA", String(localized: "IPv6 address of the domain")),
        ("MX", String(localized: "Mail servers")),
        ("NS", String(localized: "Authoritative DNS servers")),
        ("TXT", String(localized: "Free text (SPF, DKIM…)")),
        ("CNAME", String(localized: "Alias to another domain")),
        ("SOA", String(localized: "DNS zone authority")),
        ("PTR", String(localized: "Name associated with an IP address"))
    ]

    var body: some View {
        DiagnosticPage(summary: String(localized: "Asks the DNS servers for information about a domain name.")) {
            TextInput(
                label: String(localized: "Domain name"), text: $vm.dnsHost, example: "example.com",
                error: vm.dnsHostError, isData: true, onSubmit: vm.performDNSLookup)
            SelectMenu(
                label: String(localized: "Record type"), options: DiagnosticViewModel.recordTypes,
                selection: $vm.dnsRecordType, title: { $0 })
            ActionButton(String(localized: "Look Up"), isBusy: vm.isLookingUp, action: vm.performDNSLookup)
                .buttonStyle(.prominent)
                .disabled(vm.dnsHost.isBlank)
        } result: {
            ScrollView {
                VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) {
                    if let failure = vm.dnsFailure {
                        ErrorText(failure)
                    } else if let result = vm.dnsResult {
                        DataSection(String(localized: "Result, type \(vm.dnsRecordType)")) {
                            Group {
                                if result.isEmpty {
                                    StatusLabel(.empty, String(localized: "No record of this type"))
                                } else {
                                    MonoText(result)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                        }
                    }
                    DataSection(String(localized: "Record types")) {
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

// MARK: - Public IP address

private struct ExternalIPView: View {
    @ObservedObject var vm: DiagnosticViewModel

    var body: some View {
        DiagnosticPage(summary: String(localized: "IP address visible from the Internet, provided by api.ipify.org.")) {
            ActionButton(String(localized: "Show Public Address"), isBusy: vm.isFetchingIP, action: vm.fetchExternalIP)
                .buttonStyle(.prominent)
        } result: {
            if let error = vm.externalIPError {
                ErrorText(error).padding(DashboardTheme.margin)
            } else if vm.externalIP.isEmpty {
                EmptyState(
                    message: String(localized: "No address received"),
                    detail: String(localized: "The request sends this Mac’s public address to api.ipify.org."))
            } else {
                VStack(alignment: .leading, spacing: DashboardTheme.titleSpacing) {
                    Text(vm.externalIP)
                        .font(.custom("Menlo", fixedSize: 18).bold())
                        .textSelection(.enabled)
                    if let date = vm.externalIPDate { Text("Received at \(Measure.time(date))").caption() }
                    Button("Copy Address") { vm.externalIP.copyToPasteboard() }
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
