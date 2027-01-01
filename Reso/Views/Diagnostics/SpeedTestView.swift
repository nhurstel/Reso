import SwiftUI

// MARK: - SpeedTestView

struct SpeedTestView: View {
    @StateObject private var vm = SpeedTestViewModel()

    var body: some View {
        DiagnosticPage(summary: String(localized: "Measures latency and throughput with Cloudflare’s public servers (speed.cloudflare.com). Cloudflare receives this Mac’s public address. Data used: 35 MB.")) {
            RunButton(
                title: String(localized: "Start Test"), stopTitle: String(localized: "Stop Test"), isRunning: vm.isRunning,
                start: vm.start, stop: vm.stop)
        } result: {
            VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) {
                VStack(alignment: .leading, spacing: 8) {
                    if let error = vm.errorMessage {
                        ErrorText(error)
                    } else {
                        Text(phaseLabel)
                    }
                    ProgressLine(label: String(localized: "Test progress"), value: progress)
                        .opacity(vm.isRunning ? 1 : 0)
                        .accessibilityHidden(!vm.isRunning)
                }
                HStack(alignment: .top, spacing: 52) {
                    measure(String(localized: "Latency"), vm.latencyMs, digits: 0, unit: "ms")
                    measure(String(localized: "Download"), download, digits: 1, unit: "Mb/s")
                    measure(String(localized: "Upload"), vm.uploadMbps, digits: 1, unit: "Mb/s")
                }
            }
            .padding(DashboardTheme.margin)
        }
        .onChange(of: vm.errorMessage) { Announcement.post($0 ?? "") }
    }

    /// Value being measured, then final value.
    private var download: Double? {
        vm.phase == .measuringDownload ? vm.liveDownloadMbps : vm.downloadMbps
    }

    private var phaseLabel: String {
        switch vm.phase {
        case .idle:              return String(localized: "No measurement")
        case .measuringLatency:  return String(localized: "Step 1 of 3: latency")
        case .measuringDownload: return String(localized: "Step 2 of 3: download")
        case .measuringUpload:   return String(localized: "Step 3 of 3: upload")
        case .done:
            guard let finishedAt = vm.finishedAt else { return String(localized: "Test finished") }
            return String(localized: "Test finished at \(Measure.time(finishedAt))")
        }
    }

    /// Finished steps.
    private var progress: Double {
        switch vm.phase {
        case .idle, .measuringLatency: return 0
        case .measuringDownload:       return 1.0 / 3
        case .measuringUpload:         return 2.0 / 3
        case .done:                    return 1
        }
    }

    private func measure(_ title: String, _ value: Double?, digits: Int, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
            Text(value.map { Measure.text($0, digits: digits, unit: unit) } ?? Measure.absent)
                .font(DashboardTheme.valueFont.bold())
                .monospacedDigit()
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Preview

#Preview {
    SpeedTestView()
        .appSurface()
        .frame(width: 780, height: 500)
}
