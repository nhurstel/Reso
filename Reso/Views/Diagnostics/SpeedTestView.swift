import SwiftUI

// MARK: - SpeedTestView

struct SpeedTestView: View {
    @StateObject private var vm = SpeedTestViewModel()

    var body: some View {
        DiagnosticPage(summary: "Mesure de la latence et des débits avec les serveurs publics de Cloudflare (speed.cloudflare.com). Cloudflare reçoit l’adresse publique du Mac. Volume échangé : 35 Mo.") {
            RunButton(
                title: "Lancer le test", stopTitle: "Arrêter le test", isRunning: vm.isRunning,
                start: vm.start, stop: vm.stop)
        } result: {
            VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) {
                VStack(alignment: .leading, spacing: 8) {
                    if let error = vm.errorMessage {
                        ErrorText(error)
                    } else {
                        Text(phaseLabel)
                    }
                    ProgressLine(label: "Avancement du test", value: progress)
                        .opacity(vm.isRunning ? 1 : 0)
                        .accessibilityHidden(!vm.isRunning)
                }
                HStack(alignment: .top, spacing: 52) {
                    measure("Latence", vm.latencyMs, digits: 0, unit: "ms")
                    measure("Débit descendant", download, digits: 1, unit: "Mb/s")
                    measure("Débit montant", vm.uploadMbps, digits: 1, unit: "Mb/s")
                }
            }
            .padding(DashboardTheme.margin)
        }
        .onChange(of: vm.errorMessage) { Announcement.post($0 ?? "") }
    }

    /// Valeur en cours de mesure, puis valeur finale.
    private var download: Double? {
        vm.phase == .measuringDownload ? vm.liveDownloadMbps : vm.downloadMbps
    }

    private var phaseLabel: String {
        switch vm.phase {
        case .idle:              return "Aucune mesure"
        case .measuringLatency:  return "Étape 1 sur 3 : latence"
        case .measuringDownload: return "Étape 2 sur 3 : débit descendant"
        case .measuringUpload:   return "Étape 3 sur 3 : débit montant"
        case .done:              return "Test terminé" + (vm.finishedAt.map { " à \(Measure.time($0))" } ?? "")
        }
    }

    /// Étapes terminées.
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
