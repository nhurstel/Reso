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
            // Phase 1: latency
            phase = .measuringLatency
            latencyMs = await SpeedTestService.measureLatency()
            guard !Task.isCancelled else { return }

            if latencyMs == nil {
                errorMessage = String(localized: "Test not possible: Cloudflare server unreachable. Check the Internet connection, then try again.")
                phase = .idle
                return
            }

            // Phase 2: download
            phase = .measuringDownload
            liveDownloadMbps = 0
            downloadMbps = await SpeedTestService.measureDownload { [weak self] mbps in
                Task { @MainActor [weak self] in
                    self?.liveDownloadMbps = mbps
                }
            }
            guard !Task.isCancelled else { return }

            if downloadMbps == nil {
                errorMessage = String(localized: "Download measurement failed: unstable connection or timeout. Run the test again.")
                phase = .idle
                return
            }

            // Phase 3: upload
            phase = .measuringUpload
            uploadMbps = await SpeedTestService.measureUpload()
            guard !Task.isCancelled else { return }

            if uploadMbps == nil {
                errorMessage = String(localized: "Upload measurement failed: no response from the server. Run the test again.")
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

    /// Value to show in the gauge for the current phase.
    var gaugeValue: Double {
        switch phase {
        case .measuringDownload: return liveDownloadMbps
        case .done:              return downloadMbps ?? 0
        default:                 return 0
        }
    }
}
