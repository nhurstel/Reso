import SwiftUI

// MARK: - PortScannerSheet
// Common TCP ports of a device. The scan starts when the sheet opens.

struct PortScannerSheet: View {
    let host: LANHost
    @Environment(\.dismiss) private var dismiss

    @State private var results: [PortScannerService.PortResult] = []
    @State private var isScanning = false
    @State private var scannedCount = 0
    @State private var scanTask: Task<Void, Never>?

    private let total = PortScannerService.knownPorts.count

    private static let portColumn = Column(width: 60, alignment: .trailing)
    private static let serviceColumn = Column()
    private static let stateColumn = Column(width: 90)

    private var openPorts: [PortScannerService.PortResult] { results.filter(\.isOpen) }

    private var summary: String {
        if isScanning { return String(localized: "Scan: \(scannedCount) of \(total) ports") }
        return results.isEmpty ? String(localized: "Scan stopped") : String(localized: "Open ports: \(openPorts.count) of \(total)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(String(localized: "Port scan"), detail: host.displayName)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(summary).monospacedDigit()
                    Spacer()
                    MonoText(host.ipAddress)
                }
                ProgressLine(label: String(localized: "Scan progress"), value: Double(scannedCount) / Double(total))
                    .opacity(isScanning ? 1 : 0)
                    .accessibilityHidden(!isScanning)
            }
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.bottom, 6)
            table
            Rule()
            footer
        }
        .frame(width: 500, height: 500)
        .appSurface()
        .onAppear(perform: startScan)
        .onDisappear { scanTask?.cancel() }
    }

    // MARK: - Table

    private var table: some View {
        VStack(spacing: 0) {
            TableHeader {
                Text("Port").column(Self.portColumn)
                Text("Service").column(Self.serviceColumn)
                Text("State").column(Self.stateColumn)
            }
            if results.isEmpty {
                EmptyState(
                    message: isScanning ? String(localized: "Scan in progress") : String(localized: "No result"),
                    detail: isScanning ? nil : String(localized: "Scan the ports to get a result."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        // Open ports answer the question: they come first.
                        ForEach(openPorts + results.filter { !$0.isOpen }) { result in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(String(result.port)).font(DashboardTheme.dataFont).column(Self.portColumn)
                                Text(result.serviceName).column(Self.serviceColumn)
                                // Open or closed: a fact, neither a fault nor proper operation.
                                Text(result.isOpen ? "Open" : "Closed").bold(result.isOpen).column(Self.stateColumn)
                            }
                            .modifier(RowStyle())
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Button("Close") { dismiss() }
                .buttonStyle(.framed)
                .keyboardShortcut(.cancelAction)
            Spacer()
            if isScanning {
                Button("Stop Scan", action: stopScan).buttonStyle(.framed)
            }
            ActionButton(String(localized: "Scan Ports"), isBusy: isScanning, action: startScan).buttonStyle(.prominent)
        }
        .padding(.horizontal, DashboardTheme.margin)
        .padding(.vertical, 12)
    }

    // MARK: - Scan

    private func stopScan() {
        scanTask?.cancel()
        isScanning = false
    }

    private func startScan() {
        guard !isScanning else { return }
        results = []
        scannedCount = 0
        isScanning = true

        scanTask = Task {
            let found = await PortScannerService.scan(
                host: host.ipAddress,
                onProgress: { done, _ in
                    Task { @MainActor in scannedCount = done }
                }
            )
            guard !Task.isCancelled else { return }
            results = found
            isScanning = false
        }
    }
}
