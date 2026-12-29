import Foundation

// MARK: - SpeedTestViewModel

@MainActor
final class SpeedTestViewModel: ObservableObject {

    // MARK: - Phase

    enum Phase: Equatable {
        case idle
        case measuringLatency
        case measuringDownload
        case measuringUpload
        case done
    }

    // MARK: - State

    @Published var phase: Phase = .idle
    @Published var latencyMs: Double?
    @Published var downloadMbps: Double?
    @Published var uploadMbps: Double?
    @Published var liveDownloadMbps: Double = 0
    @Published var errorMessage: String?
    @Published private(set) var finishedAt: Date?

    var isRunning: Bool {
        phase != .idle && phase != .done
    }

    // MARK: - Private

    private var testTask: Task<Void, Never>?

    // MARK: - Actions

    func start() {
        guard !isRunning else { return }
        reset()

        testTask = Task {
            // Phase 1 — Latence
            phase = .measuringLatency
            latencyMs = await SpeedTestService.measureLatency()
            guard !Task.isCancelled else { return }

            if latencyMs == nil {
                errorMessage = "Test impossible : serveur Cloudflare inaccessible. Vérifier la connexion à Internet, puis recommencer."
                phase = .idle
                return
            }

            // Phase 2 — Débit descendant
            phase = .measuringDownload
            liveDownloadMbps = 0
            downloadMbps = await SpeedTestService.measureDownload { [weak self] mbps in
                Task { @MainActor [weak self] in
                    self?.liveDownloadMbps = mbps
                }
            }
            guard !Task.isCancelled else { return }

            if downloadMbps == nil {
                errorMessage = "Mesure du débit descendant impossible : connexion instable ou délai dépassé. Lancer de nouveau le test."
                phase = .idle
                return
            }

            // Phase 3 — Débit montant
            phase = .measuringUpload
            uploadMbps = await SpeedTestService.measureUpload()
            guard !Task.isCancelled else { return }

            if uploadMbps == nil {
                errorMessage = "Mesure du débit montant impossible : aucune réponse du serveur. Lancer de nouveau le test."
            }
            finishedAt = Date()
            phase = .done
        }
    }

    func stop() {
        testTask?.cancel()
        testTask = nil
        phase = .idle
    }

    // MARK: - Helpers

    private func reset() {
        latencyMs = nil
        downloadMbps = nil
        uploadMbps = nil
        liveDownloadMbps = 0
        errorMessage = nil
        phase = .idle
    }

    /// Valeur à afficher dans la jauge selon la phase courante.
    var gaugeValue: Double {
        switch phase {
        case .measuringDownload: return liveDownloadMbps
        case .done:              return downloadMbps ?? 0
        default:                 return 0
        }
    }
}
