import SwiftUI

// MARK: - PortScannerSheet
// Ports TCP courants d'un équipement. L'analyse démarre à l'ouverture.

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
        if isScanning { return "Analyse : \(scannedCount) sur \(total) ports" }
        return results.isEmpty ? "Analyse arrêtée" : "Ports ouverts : \(openPorts.count) sur \(total)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader("Analyse des ports", detail: host.displayName)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(summary).monospacedDigit()
                    Spacer()
                    MonoText(host.ipAddress)
                }
                ProgressLine(label: "Avancement de l’analyse", value: Double(scannedCount) / Double(total))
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

    // MARK: - Tableau

    private var table: some View {
        VStack(spacing: 0) {
            TableHeader {
                Text("Port").column(Self.portColumn)
                Text("Service").column(Self.serviceColumn)
                Text("État").column(Self.stateColumn)
            }
            if results.isEmpty {
                EmptyState(
                    message: isScanning ? "Analyse en cours" : "Aucun résultat",
                    detail: isScanning ? nil : "Analyser les ports pour obtenir un résultat.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        // Les ports ouverts répondent à la question posée : ils passent en premier.
                        ForEach(openPorts + results.filter { !$0.isOpen }) { result in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(String(result.port)).font(DashboardTheme.dataFont).column(Self.portColumn)
                                Text(result.serviceName).column(Self.serviceColumn)
                                // Ouvert ou fermé : un constat, ni défaut ni bon fonctionnement.
                                Text(result.isOpen ? "Ouvert" : "Fermé").bold(result.isOpen).column(Self.stateColumn)
                            }
                            .modifier(RowStyle())
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Pied

    private var footer: some View {
        HStack(spacing: 10) {
            Button("Fermer la fenêtre") { dismiss() }
                .buttonStyle(.framed)
                .keyboardShortcut(.cancelAction)
            Spacer()
            if isScanning {
                Button("Arrêter l’analyse", action: stopScan).buttonStyle(.framed)
            }
            ActionButton("Analyser les ports", isBusy: isScanning, action: startScan).buttonStyle(.prominent)
        }
        .padding(.horizontal, DashboardTheme.margin)
        .padding(.vertical, 12)
    }

    // MARK: - Analyse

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
