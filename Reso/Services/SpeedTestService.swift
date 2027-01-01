import Foundation

// MARK: - SpeedTestService
// Measures latency, download (25 MB) and upload (10 MB) through the public
// endpoints of Cloudflare Speed Test; no authentication required.

enum SpeedTestService {

    private static let base = "https://speed.cloudflare.com"

    // MARK: - Latency (RTT to 1.1.1.1)

    /// Returns the RTT to the test server in milliseconds.
    static func measureLatency() async -> Double? {
        guard let url = URL(string: "\(base)/__down?bytes=100") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        let start = CFAbsoluteTimeGetCurrent()
        guard let (_, response) = try? await URLSession.shared.data(for: req), isSuccess(response) else { return nil }
        return (CFAbsoluteTimeGetCurrent() - start) * 1000
    }

    // MARK: - Download (25 MB, live progress through the URLSession delegate)

    /// Returns the speed in Mbps, or nil on error or cancellation.
    static func measureDownload(
        from url: URL? = URL(string: "\(base)/__down?bytes=25000000"),
        configuration: URLSessionConfiguration = .ephemeral,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async -> Double? {
        guard let url else { return nil }
        let meter = DownloadMeter(onProgress)
        let session = URLSession(configuration: configuration, delegate: meter, delegateQueue: nil)
        // The session retains its delegate until it is invalidated.
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: URLRequest(url: url, timeoutInterval: 60))
        return await withTaskCancellationHandler {
            await withCheckedContinuation { meter.start(task, $0) }
        } onCancel: {
            task.cancel()
        }
    }

    private static func isSuccess(_ response: URLResponse?) -> Bool {
        (response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false
    }

    /// Counts the received bytes. Delegate calls are serialized by the session.
    private final class DownloadMeter: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private var totalBytes = 0
        private var startTime: CFAbsoluteTime = 0
        private var continuation: CheckedContinuation<Double?, Never>?
        private let onProgress: @Sendable (Double) -> Void

        init(_ onProgress: @escaping @Sendable (Double) -> Void) { self.onProgress = onProgress }

        func start(_ task: URLSessionDataTask, _ continuation: CheckedContinuation<Double?, Never>) {
            self.continuation = continuation
            startTime = CFAbsoluteTimeGetCurrent()
            task.resume()
        }

        private var elapsed: Double { CFAbsoluteTimeGetCurrent() - startTime }
        private var megabitsPerSecond: Double { Double(totalBytes) * 8 / elapsed / 1_000_000 }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            totalBytes += data.count
            if elapsed > 0.1 { onProgress(megabitsPerSecond) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let succeeded = error == nil && SpeedTestService.isSuccess(task.response) && totalBytes > 0 && elapsed > 0
            continuation?.resume(returning: succeeded ? megabitsPerSecond : nil)
            continuation = nil
        }
    }

    // MARK: - Upload (10 MB POST)

    /// Returns the upload speed in Mbps.
    static func measureUpload() async -> Double? {
        guard let url = URL(string: "\(base)/__up") else { return nil }
        let data = Data(count: 10_000_000)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 60
        let start = CFAbsoluteTimeGetCurrent()
        do {
            let (_, response) = try await URLSession.shared.upload(for: req, from: data)
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  elapsed > 0 else { return nil }
            return Double(data.count) * 8 / elapsed / 1_000_000
        } catch {
            return nil
        }
    }
}
