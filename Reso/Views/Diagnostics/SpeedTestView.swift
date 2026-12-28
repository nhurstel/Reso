import SwiftUI

// MARK: - SpeedTestView

struct SpeedTestView: View {
    @StateObject private var vm = SpeedTestViewModel()

    var body: some View {
        VStack(spacing: 0) {
            description
            if let err = vm.errorMessage {
                errorBanner(err)
            }
            Spacer()
            gaugeSection
            Spacer()
            metricsRow
            Spacer()
            controlButton
                .padding(.bottom, 20)
        }
        .padding(.horizontal, DashboardTheme.contentPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.25), value: vm.errorMessage)
    }

    // MARK: - Erreur

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(DashboardTheme.destructive)
            Text(message)
                .font(.caption)
                .foregroundStyle(DashboardTheme.textSecondary)
            Spacer()
            Button {
                vm.errorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(DashboardTheme.destructive.opacity(0.08))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(DashboardTheme.destructive.opacity(0.3), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(.top, 8)
    }

    // MARK: - Description

    private var description: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(DashboardTheme.accentText)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("Mesure de la latence et des débits descendant (25 Mo) et montant (10 Mo) avec les serveurs publics de Cloudflare.")
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.textSecondary)
                HStack(spacing: 4) {
                    Image(systemName: "lock.shield")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.textTertiary)
                    Text("Données envoyées vers speed.cloudflare.com — aucune information personnelle collectée.")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
            }
            Spacer()
        }
        .padding(.top, 12)
    }

    // MARK: - Gauge

    private var gaugeSection: some View {
        VStack(spacing: 10) {
            SpeedGauge(
                value: vm.gaugeValue,
                phase: vm.phase
            )
            .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.3), value: vm.gaugeValue)

            Text(phaseLabel)
                .font(.caption)
                .foregroundStyle(DashboardTheme.textTertiary)
                .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.2), value: vm.phase)
        }
    }

    private var phaseLabel: String {
        switch vm.phase {
        case .idle:               return "Prêt"
        case .measuringLatency:   return "Mesure de la latence…"
        case .measuringDownload:  return "Mesure du débit descendant…"
        case .measuringUpload:    return "Mesure du débit montant…"
        case .done:               return "Test terminé"
        }
    }

    // MARK: - Metrics

    private var metricsRow: some View {
        HStack(spacing: 12) {
            SpeedMetricCard(
                title: "Latence",
                value: vm.latencyMs.map { String(format: "%.0f", $0) } ?? "—",
                unit: "ms",
                icon: "bolt.horizontal",
                isActive: vm.phase == .measuringLatency
            )
            SpeedMetricCard(
                title: "Débit descendant",
                value: vm.downloadMbps.map { String(format: "%.1f", $0) } ?? "—",
                unit: "Mbit/s",
                icon: "arrow.down.circle",
                isActive: vm.phase == .measuringDownload
            )
            SpeedMetricCard(
                title: "Débit montant",
                value: vm.uploadMbps.map { String(format: "%.1f", $0) } ?? "—",
                unit: "Mbit/s",
                icon: "arrow.up.circle",
                isActive: vm.phase == .measuringUpload
            )
        }
    }

    // MARK: - Button

    private var controlButton: some View {
        Group {
            if vm.isRunning {
                Button("Arrêter") { vm.stop() }
                    .buttonStyle(DashboardDestructiveButtonStyle())
            } else {
                Button(vm.phase == .done ? "Relancer le test" : "Lancer le test") {
                    vm.start()
                }
                .buttonStyle(DashboardPrimaryButtonStyle())
            }
        }
    }
}

// MARK: - SpeedGauge

struct SpeedGauge: View {
    let value: Double
    let phase: SpeedTestViewModel.Phase

    private let maxMbps: Double = 200
    private var progress: Double { min(value / maxMbps, 1.0) }

    // Arc : de 135° à 405° (270° de sweep), trim de 0.375 à 0.875 dans le cercle complet
    private let arcStart: Double = 0.375
    private let arcSpan: Double = 0.5

    var body: some View {
        ZStack {
            // Fond de l'arc
            Circle()
                .trim(from: arcStart, to: arcStart + arcSpan)
                .stroke(DashboardTheme.inputFill, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))

            // Arc de valeur
            Circle()
                .trim(from: arcStart, to: arcStart + arcSpan * progress)
                .stroke(
                    LinearGradient(
                        colors: [DashboardTheme.brandCorail, DashboardTheme.brandPeach],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 10, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            // Valeur centrale
            VStack(spacing: 2) {
                if phase == .measuringDownload || (phase == .done && value > 0) {
                    Text(String(format: "%.1f", value))
                        .font(.system(size: 32, weight: .bold, design: .monospaced))
                        .foregroundStyle(DashboardTheme.textPrimary)
                    Text("Mbit/s")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DashboardTheme.textTertiary)
                } else if phase == .measuringLatency || phase == .measuringUpload {
                    ProgressView()
                        .scaleEffect(0.9)
                        .tint(DashboardTheme.accent)
                } else {
                    Image(systemName: "speedometer")
                        .font(.system(size: 28))
                        .foregroundStyle(DashboardTheme.accent.opacity(0.4))
                        .symbolRenderingMode(.hierarchical)
                }
            }
        }
        .frame(width: 160, height: 160)
    }
}

// MARK: - SpeedMetricCard

struct SpeedMetricCard: View {
    let title: String
    let value: String
    let unit: String
    let icon: String
    let isActive: Bool

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(isActive ? DashboardTheme.accentText : DashboardTheme.textTertiary)
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(isActive ? DashboardTheme.accentText : DashboardTheme.textTertiary)
            }
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 18, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DashboardTheme.textPrimary)
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .glassCard(padding: 0, cornerRadius: 12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isActive ? DashboardTheme.accent.opacity(0.35) : .clear, lineWidth: 1)
        )
        .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.2), value: isActive)
    }
}
