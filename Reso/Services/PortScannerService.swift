import Foundation
import Network

// MARK: - PortScannerService
// Scan TCP des ports courants d'un hôte via NWConnection.
// Pas de privilèges root requis.

enum PortScannerService {

    struct PortResult: Identifiable {
        let port: UInt16
        let isOpen: Bool
        let serviceName: String
        var id: UInt16 { port }
    }

    // Ports courants (port, nom du service)
    static let knownPorts: [(UInt16, String)] = [
        (21,   "FTP"),
        (22,   "SSH"),
        (23,   "Telnet"),
        (25,   "SMTP"),
        (53,   "DNS"),
        (80,   "HTTP"),
        (110,  "POP3"),
        (143,  "IMAP"),
        (443,  "HTTPS"),
        (445,  "SMB"),
        (548,  "AFP"),
        (554,  "RTSP"),
        (3306, "MySQL"),
        (3389, "RDP"),
        (5000, "UPnP"),
        (5900, "VNC"),
        (8080, "HTTP Alt"),
        (8443, "HTTPS Alt"),
        (9100, "Impression"),
    ]

    // MARK: - Scan complet (concurrence limitée à 20)

    static func scan(
        host: String,
        ports: [(UInt16, String)] = knownPorts,
        concurrency: Int = 20,
        timeout: TimeInterval = 1.5,
        onProgress: @escaping @Sendable (Int, Int) -> Void
    ) async -> [PortResult] {
        await withTaskGroup(of: PortResult.self) { group in
            var results: [PortResult] = []
            func collect(_ result: PortResult) {
                results.append(result)
                onProgress(results.count, ports.count)
            }
            for (index, (port, name)) in ports.enumerated() {
                if Task.isCancelled { break }
                if index >= concurrency, let result = await group.next() { collect(result) }
                group.addTask {
                    let open = await isPortOpen(host: host, port: port, timeout: timeout)
                    return PortResult(port: port, isOpen: open, serviceName: name)
                }
            }
            for await result in group { collect(result) }
            return results.sorted { $0.port < $1.port }
        }
    }

    // MARK: - Test d'un port individuel via NWConnection

    static func isPortOpen(host: String, port: UInt16, timeout: TimeInterval) async -> Bool {
        await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "portscan.\(host).\(port)")
            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                continuation.resume(returning: false)
                return
            }
            let connection = NWConnection(
                host: NWEndpoint.Host(host),
                port: nwPort,
                using: .tcp
            )
            // Once protège la continuation contre les appels multiples.
            // Toutes les opérations passent par `queue` (serial) — accès sérialisé.
            let once = Once()

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    once.run {
                        connection.cancel()
                        continuation.resume(returning: true)
                    }
                case .failed:
                    once.run {
                        connection.cancel()
                        continuation.resume(returning: false)
                    }
                default:
                    break
                }
            }

            connection.start(queue: queue)

            queue.asyncAfter(deadline: .now() + timeout) {
                once.run {
                    connection.cancel()
                    continuation.resume(returning: false)
                }
            }
        }
    }
}

// MARK: - Once
// Garantit qu'un bloc ne s'exécute qu'une seule fois, même depuis des closures concurrentes.

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func run(_ block: () -> Void) {
        lock.lock()
        guard !done else { lock.unlock(); return }
        done = true
        lock.unlock()
        block()
    }
}
