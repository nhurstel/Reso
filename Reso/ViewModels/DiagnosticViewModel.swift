import Foundation
import Combine

// MARK: - DiagnosticViewModel

@MainActor
final class DiagnosticViewModel: ObservableObject {

    // MARK: - Tab selection

    enum DiagnosticTab: String, CaseIterable, Identifiable {
        case ping = "Ping"
        case traceroute = "Traceroute"
        case dns = "Résolution DNS"
        case externalIP = "IP publique"
        case speedTest  = "Débit"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .ping:       return "bolt.horizontal"
            case .traceroute: return "point.3.connected.trianglepath.dotted"
            case .dns:        return "magnifyingglass"
            case .externalIP: return "globe"
            case .speedTest:  return "speedometer"
            }
        }
    }

    @Published var selectedTab: DiagnosticTab = .ping

    // MARK: - Ping state

    @Published var pingHost: String = "8.8.8.8"
    @Published var pingCount: Int = 10
    @Published var pingOutput: [String] = []
    @Published var isPinging: Bool = false
    private var pingTask: Task<Void, Never>?

    // MARK: - DNS state

    @Published var dnsHost: String = ""
    @Published var dnsRecordType: String = "A"
    @Published var dnsResult: String = ""
    @Published var isLookingUp: Bool = false

    static let recordTypes = ["A", "AAAA", "MX", "NS", "CNAME", "TXT", "SOA", "PTR"]

    // MARK: - Traceroute state

    @Published var tracerouteHost: String = "8.8.8.8"
    @Published var tracerouteMaxHops: Int = 30
    @Published var tracerouteOutput: [String] = []
    @Published var tracerouteHops: [TracerouteHop] = []
    @Published var isTracing: Bool = false
    private var tracerouteTask: Task<Void, Never>?

    // MARK: - External IP state

    @Published var externalIP: String = ""
    @Published var isFetchingIP: Bool = false

    // MARK: - Ping actions

    private static let invalidHost = "Hôte invalide. Saisir un nom de domaine ou une adresse IP."

    func startPing() {
        guard !isPinging else { return }
        let host = pingHost.trimmed
        guard DiagnosticService.isValidHost(host) else { pingOutput = [Self.invalidHost]; return }

        isPinging = true
        pingOutput = ["--- Ping \(host) ---"]
        pingTask = Task {
            for await event in DiagnosticService.ping(host: host, count: pingCount) {
                guard !Task.isCancelled else { return }
                switch event {
                case .line(let line): if !line.isEmpty { pingOutput.append(line) }
                case .exit(let status): pingOutput.append(Self.ending(status))
                }
            }
            if !Task.isCancelled { isPinging = false }
        }
    }

    func stopPing() {
        guard isPinging else { return }
        pingTask?.cancel()
        isPinging = false
        pingOutput.append("--- Annulé ---")
    }

    private static func ending(_ status: Int32) -> String {
        status == 0 ? "--- Terminé ---" : "--- Terminé (code \(status)) ---"
    }

    // MARK: - Traceroute actions

    func startTraceroute() {
        guard !isTracing else { return }
        let host = tracerouteHost.trimmed
        tracerouteHops = []
        guard DiagnosticService.isValidHost(host) else { tracerouteOutput = [Self.invalidHost]; return }

        isTracing = true
        tracerouteOutput = ["--- Traceroute vers \(host) ---"]
        tracerouteTask = Task {
            var parser = TracerouteParser()
            for await event in DiagnosticService.traceroute(host: host, maxHops: tracerouteMaxHops) {
                guard !Task.isCancelled else { return }
                switch event {
                case .line(let line):
                    guard !line.isEmpty else { continue }
                    tracerouteOutput.append(line)
                    parser.consume(line)
                    tracerouteHops = parser.hops
                case .exit(let status):
                    tracerouteOutput.append(Self.ending(status))
                }
            }
            if !Task.isCancelled { isTracing = false }
        }
    }

    func stopTraceroute() {
        guard isTracing else { return }
        tracerouteTask?.cancel()
        isTracing = false
        tracerouteOutput.append("--- Annulé ---")
    }

    // MARK: - DNS actions

    func performDNSLookup() {
        guard !isLookingUp else { return }
        // Les enregistrements de service (_dmarc, _sip._tcp) contiennent des soulignés.
        let host = dnsHost.trimmed
        guard DiagnosticService.isValidHost(host.replacingOccurrences(of: "_", with: "")) else {
            dnsResult = Self.invalidHost
            return
        }

        isLookingUp = true
        dnsResult = ""

        Task {
            let result = await DiagnosticService.dnsLookup(host: host, recordType: dnsRecordType)
            dnsResult = result
            isLookingUp = false
        }
    }

    // MARK: - External IP actions

    func fetchExternalIP() {
        guard !isFetchingIP else { return }
        isFetchingIP = true
        externalIP = ""

        Task {
            let ip = await DiagnosticService.fetchExternalIP()
            externalIP = ip
            isFetchingIP = false
        }
    }
}
