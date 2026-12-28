import SwiftUI

// MARK: - TracerouteView
// Traceroute visuel avec représentation graphique des hops.

struct TracerouteView: View {
    @ObservedObject var vm: DiagnosticViewModel
    @State private var showRawOutput = false

    var body: some View {
        VStack(spacing: 12) {
            // Description
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.accentText)
                Text("Chemin réseau vers un hôte : routeurs intermédiaires et latence de chacun.")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, DashboardTheme.contentPadding)

            // Controls
            HStack(spacing: 8) {
                DashboardTextField(placeholder: "Nom d’hôte ou adresse IP (exemples : google.com, 8.8.8.8)", text: $vm.tracerouteHost)
                    .onSubmit { vm.startTraceroute() }

                Stepper("Sauts : \(vm.tracerouteMaxHops)", value: $vm.tracerouteMaxHops, in: 5...64)
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .frame(width: 120)
                    .help("Nombre maximal de sauts (routeurs traversés)")

                if vm.isTracing {
                    Button("Arrêter") { vm.stopTraceroute() }
                        .buttonStyle(DashboardDestructiveButtonStyle())
                } else {
                    Button("Lancer") { vm.startTraceroute() }
                        .buttonStyle(DashboardPrimaryButtonStyle())
                        .disabled(vm.tracerouteHost.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(.horizontal, DashboardTheme.contentPadding)

            // Toggle raw/visual
            if !vm.tracerouteHops.isEmpty || vm.isTracing {
                HStack {
                    Spacer()
                    Picker("", selection: $showRawOutput) {
                        Text("Visuel").tag(false)
                        Text("Brut").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }
                .padding(.horizontal, DashboardTheme.contentPadding)
            }

            // Content
            if showRawOutput {
                rawOutputView
            } else if !vm.tracerouteHops.isEmpty {
                visualTraceroute
            } else if vm.isTracing {
                Spacer()
                ProgressView("Traceroute en cours…")
                    .tint(DashboardTheme.accent)
                    .foregroundStyle(DashboardTheme.textSecondary)
                Spacer()
            } else {
                Spacer()
                traceroutePlaceholder
                Spacer()
            }
        }
        .padding(.vertical)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Visual traceroute

    private var visualTraceroute: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Source
                hopNode(
                    label: "Ce Mac",
                    sublabel: "Source",
                    icon: "desktopcomputer",
                    color: DashboardTheme.accent,
                    latency: nil,
                    isFirst: true,
                    isLast: false
                )

                // Hops
                ForEach(Array(vm.tracerouteHops.enumerated()), id: \.element.id) { index, hop in
                    hopNode(
                        label: hop.hostname ?? hop.ip ?? "* * *",
                        sublabel: hop.ip != nil && hop.hostname != nil ? hop.ip : nil,
                        icon: hopIcon(for: hop, index: index),
                        color: hopColor(for: hop),
                        latency: hop.averageLatency,
                        isFirst: false,
                        isLast: !vm.isTracing && index == vm.tracerouteHops.count - 1
                    )
                }

                // Loading indicator for next hop
                if vm.isTracing {
                    HStack(spacing: 0) {
                        // Line
                        VStack(spacing: 0) {
                            Rectangle()
                                .fill(DashboardTheme.subtleBorder)
                                .frame(width: 2, height: 20)
                            ProgressView()
                                .controlSize(.small)
                                .tint(DashboardTheme.accent)
                                .padding(4)
                        }
                        .frame(width: 48)

                        Spacer()
                    }
                    .padding(.leading, DashboardTheme.contentPadding)
                }
            }
            .padding(.vertical, 16)
        }
    }

    // MARK: - Hop node

    private func hopNode(
        label: String,
        sublabel: String?,
        icon: String,
        color: Color,
        latency: Double?,
        isFirst: Bool,
        isLast: Bool
    ) -> some View {
        HStack(alignment: .center, spacing: 0) {
            // Timeline column
            VStack(spacing: 0) {
                Rectangle()
                    .fill(isFirst ? .clear : DashboardTheme.subtleBorder)
                    .frame(width: 2, height: 16)

                ZStack {
                    Circle()
                        .fill(color.opacity(0.15))
                        .frame(width: 32, height: 32)
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(color)
                }

                Rectangle()
                    .fill(isLast ? .clear : DashboardTheme.subtleBorder)
                    .frame(width: 2, height: 16)
            }
            .frame(width: 48)

            // Info
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(DashboardTheme.textPrimary)
                        .lineLimit(1)

                    if let sublabel {
                        MonoText(text: sublabel, color: DashboardTheme.textTertiary, size: 11)
                    }
                }

                Spacer()

                // Latency bar
                if let latency {
                    HStack(spacing: 8) {
                        latencyBar(latency)
                        MonoText(text: String(format: "%.1f ms", latency), color: latencyColor(latency), size: 12)
                            .frame(width: 72, alignment: .trailing)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassCard(padding: 0)
            .padding(.trailing, DashboardTheme.contentPadding)
        }
        .padding(.leading, DashboardTheme.contentPadding)
    }

    // MARK: - Latency bar

    private func latencyBar(_ latency: Double) -> some View {
        let maxLatency: Double = 200
        let ratio = min(latency / maxLatency, 1.0)

        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(DashboardTheme.inputFill)

                RoundedRectangle(cornerRadius: 3)
                    .fill(
                        LinearGradient(
                            colors: [latencyColor(latency).opacity(0.8), latencyColor(latency)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: geo.size.width * ratio)
            }
        }
        .frame(width: 80, height: 6)
    }

    // MARK: - Raw output

    private var rawOutputView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(vm.tracerouteOutput.enumerated()), id: \.offset) { idx, line in
                        Text(line)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .foregroundStyle(tracerouteLineColor(line))
                            .id(idx)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .glassCard(padding: 0)
            .padding(.horizontal, DashboardTheme.contentPadding)
            .onChange(of: vm.tracerouteOutput.count) { _ in
                if let last = vm.tracerouteOutput.indices.last {
                    withAnimation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.15)) {
                        proxy.scrollTo(last, anchor: .bottom)
                    }
                }
            }
        }
    }

    // MARK: - Placeholder

    private var traceroutePlaceholder: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(DashboardTheme.accent.opacity(0.08))
                    .frame(width: 80, height: 80)
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 32))
                    .foregroundStyle(DashboardTheme.accent.opacity(0.6))
            }
            Text("Saisir un nom d’hôte ou une adresse IP, puis lancer le traceroute")
                .foregroundStyle(DashboardTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
        }
    }

    // MARK: - Helpers

    private func hopIcon(for hop: TracerouteHop, index: Int) -> String {
        if hop.isTimeout { return "questionmark.circle" }
        if index == vm.tracerouteHops.count - 1 && !vm.isTracing { return "server.rack" }
        return "arrow.triangle.branch"
    }

    private func hopColor(for hop: TracerouteHop) -> Color {
        if hop.isTimeout { return DashboardTheme.textTertiary }
        guard let latency = hop.averageLatency else { return DashboardTheme.textSecondary }
        return latencyColor(latency)
    }

    private func latencyColor(_ latency: Double) -> Color {
        if latency < 20 { return DashboardTheme.success }
        if latency < 100 { return DashboardTheme.warning }
        return DashboardTheme.destructive
    }

    private func tracerouteLineColor(_ line: String) -> Color {
        if line.hasPrefix("---") { return DashboardTheme.textTertiary }
        if line.contains("*") { return DashboardTheme.warning }
        return DashboardTheme.textPrimary
    }
}

// MARK: - Preview

#Preview {
    TracerouteView(vm: DiagnosticViewModel())
        .frame(width: 700, height: 500)
}
