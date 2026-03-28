import Foundation

// MARK: - SpeedTestService
// Mesure latence, débit descendant (25 Mo) et montant (10 Mo) via les endpoints
// publics Cloudflare Speed Test — aucune authentification requise.

enum SpeedTestService {

    private static let base = "https://speed.cloudflare.com"

    // MARK: - Latence (RTT vers 1.1.1.1)

    /// Retourne le RTT en millisecondes vers le serveur de test.
    static func measureLatency() async -> Double? {
        guard let url = URL(string: "\(base)/__down?bytes=100") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        let start = CFAbsoluteTimeGetCurrent()
        guard (try? await URLSession.shared.data(for: req)) != nil else { return nil }
        return (CFAbsoluteTimeGetCurrent() - start) * 1000
    }

    // MARK: - Débit descendant (25 Mo, progression en temps réel via délégation URLSession)

    /// Retourne le débit en Mbps. `onProgress` est appelé périodiquement avec la valeur courante.
    static func measureDownload(
        onProgress: @escaping @Sendable (Double) -> Void
    ) async -> Double? {
        guard let url = URL(string: "\(base)/__down?bytes=25000000") else { return nil }

        // Délégué interne — capturé par la session éphémère, libéré à la fin.
        final class DownloadDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
            var totalBytes: Int64 = 0
            var startTime: CFAbsoluteTime = 0
            var continuation: CheckedContinuation<Double?, Never>?
            let onProgress: @Sendable (Double) -> Void

            init(_ onProgress: @escaping @Sendable (Double) -> Void) {
                self.onProgress = onProgress
            }

            func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
                totalBytes += Int64(data.count)
                let elapsed = CFAbsoluteTimeGetCurrent() - startTime
                guard elapsed > 0.1 else { return }
                onProgress(Double(totalBytes) * 8 / elapsed / 1_000_000)
            }

            func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
                let elapsed = CFAbsoluteTimeGetCurrent() - startTime
                let result: Double? = (elapsed > 0 && error == nil)
                    ? Double(totalBytes) * 8 / elapsed / 1_000_000
                    : nil
                continuation?.resume(returning: result)
            }
        }

        return await withCheckedContinuation { continuation in
            let delegate = DownloadDelegate(onProgress)
            delegate.continuation = continuation
            let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
            var req = URLRequest(url: url)
            req.timeoutInterval = 60
            delegate.startTime = CFAbsoluteTimeGetCurrent()
            session.dataTask(with: req).resume()
        }
    }

    // MARK: - Débit montant (10 Mo POST)

    /// Retourne le débit d'envoi en Mbps.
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
