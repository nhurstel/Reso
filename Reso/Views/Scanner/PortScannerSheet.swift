import SwiftUI

// MARK: - PortScannerSheet

struct PortScannerSheet: View {
    let host: LANHost
    @Environment(\.dismiss) private var dismiss

    @State private var results: [PortScannerService.PortResult] = []
    @State private var isScanning = false
    @State private var scannedCount = 0
    @State private var scanTask: Task<Void, Never>?

    private let total = PortScannerService.knownPorts.count

    private var openPorts: [PortScannerService.PortResult] {
        results.filter { $0.isOpen }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            DashboardDivider()
            content
            DashboardDivider()
            footer
        }
        .frame(width: 460, height: 500)
        .background(DashboardTheme.background)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(DashboardTheme.accent.opacity(0.1))
                    .frame(width: 44, height: 44)
                Image(systemName: "checkerboard.shield")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(DashboardTheme.accentText)
                    .symbolRenderingMode(.hierarchical)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Scanner de ports")
                    .font(.headline)
                    .foregroundStyle(DashboardTheme.textPrimary)
                Text("\(host.displayName) · \(host.ipAddress)")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textSecondary)
            }
            Spacer()
            Button {
                scanTask?.cancel()
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(20)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if results.isEmpty && !isScanning {
            idleState
        } else if isScanning {
            scanningState
        } else {
            resultsList
        }
    }

    private var idleState: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkerboard.shield")
                .font(.system(size: 44))
                .foregroundStyle(DashboardTheme.accent.opacity(0.45))
                .symbolRenderingMode(.hierarchical)
            Text("Teste \(total) ports courants")
                .font(.title3.bold())
                .foregroundStyle(DashboardTheme.textPrimary)
            Text("FTP, SSH, HTTP, HTTPS, SMB, RDP, VNC et plus encore.")
                .font(.callout)
                .foregroundStyle(DashboardTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var scanningState: some View {
        VStack(spacing: 20) {
            Spacer()
            ProgressView(value: Double(scannedCount), total: Double(total))
                .tint(DashboardTheme.accent)
                .padding(.horizontal, 48)
            Text("Analyse \(scannedCount)/\(total) ports…")
                .font(.callout)
                .foregroundStyle(DashboardTheme.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var resultsList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 1) {
                ForEach(results) { result in
                    PortResultRow(result: result)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            if !results.isEmpty && !isScanning {
                HStack(spacing: 6) {
                    Circle()
                        .fill(openPorts.isEmpty ? DashboardTheme.textTertiary : DashboardTheme.success)
                        .frame(width: 7, height: 7)
                    Text(openPorts.isEmpty
                         ? "Aucun port ouvert"
                         : "\(openPorts.count) port\(openPorts.count > 1 ? "s" : "") ouvert\(openPorts.count > 1 ? "s" : "")")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textSecondary)
                }
            } else {
                Spacer()
            }
            Spacer()
            if isScanning {
                Button("Annuler") {
                    scanTask?.cancel()
                    isScanning = false
                }
                .buttonStyle(DashboardSecondaryButtonStyle())
            } else {
                Button(results.isEmpty ? "Lancer le scan" : "Rescanner") {
                    startScan()
                }
                .buttonStyle(DashboardPrimaryButtonStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Scan

    private func startScan() {
        results = []
        scannedCount = 0
        isScanning = true

        scanTask = Task {
            let r = await PortScannerService.scan(
                host: host.ipAddress,
                onProgress: { done, _ in
                    Task { @MainActor in scannedCount = done }
                }
            )
            guard !Task.isCancelled else { return }
            results = r
            isScanning = false
        }
    }
}

// MARK: - PortResultRow

struct PortResultRow: View {
    let result: PortScannerService.PortResult
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(result.isOpen ? DashboardTheme.success : DashboardTheme.textTertiary.opacity(0.25))
                .frame(width: 8, height: 8)

            MonoText(text: String(result.port), color: DashboardTheme.textSecondary, size: 12)
                .frame(width: 44, alignment: .leading)

            Text(result.serviceName)
                .font(.callout)
                .foregroundStyle(result.isOpen ? DashboardTheme.textPrimary : DashboardTheme.textTertiary)

            Spacer()

            if result.isOpen {
                PillBadge(text: "Ouvert", color: DashboardTheme.success)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isHovered ? DashboardTheme.hoverFill : .clear)
        )
        .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.12), value: isHovered)
        .onHover { isHovered = $0 }
    }
}
