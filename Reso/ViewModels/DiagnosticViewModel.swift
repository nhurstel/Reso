import Foundation
import Combine

// MARK: - DiagnosticViewModel

@MainActor
final class DiagnosticViewModel: ObservableObject {

    // MARK: - Tab selection

    enum DiagnosticTab: String, CaseIterable, Identifiable {
        case ping = "Ping"
        case traceroute = "Traceroute"
        case dns = "DNS Lookup"
        case externalIP = "IP Externe"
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
    private var pingProcess: Process?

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
    private var tracerouteProcess: Process?

    // MARK: - External IP state

    @Published var externalIP: String = ""
    @Published var isFetchingIP: Bool = false

    // MARK: - Ping actions

    func startPing() {
        guard !isPinging else { return }
        let host = pingHost.trimmingCharacters(in: .whitespaces)
        guard DiagnosticService.isValidHost(host) else { return }

        isPinging = true
        pingOutput = ["--- Ping \(host) ---"]

        pingProcess = DiagnosticService.ping(
            host: host,
            count: pingCount,
            onLine: { [weak self] text in
                Task { @MainActor in
                    guard let self else { return }
                    // Découper le texte multi-lignes en lignes individuelles
                    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
                        .map(String.init)
                        .filter { !$0.isEmpty }
                    self.pingOutput.append(contentsOf: lines)
                }
            },
            onComplete: { [weak self] status in
                Task { @MainActor in
                    guard let self else { return }
                    self.isPinging = false
                    self.pingOutput.append(status == 0 ? "--- Terminé ---" : "--- Terminé (code \(status)) ---")
                    self.pingProcess = nil
                }
            }
        )
    }

    func stopPing() {
        (pingProcess?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        pingProcess?.terminate()
        pingProcess = nil
        isPinging = false
        pingOutput.append("--- Annulé ---")
    }

    // MARK: - Traceroute actions

    func startTraceroute() {
        guard !isTracing else { return }
        let host = tracerouteHost.trimmingCharacters(in: .whitespaces)
        guard DiagnosticService.isValidHost(host) else { return }

        isTracing = true
        tracerouteOutput = ["--- Traceroute vers \(host) ---"]
        tracerouteHops = []

        tracerouteProcess = DiagnosticService.traceroute(
            host: host,
            maxHops: tracerouteMaxHops,
            onLine: { [weak self] text in
                Task { @MainActor in
                    guard let self else { return }
                    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
                        .map(String.init)
                        .filter { !$0.isEmpty }
                    self.tracerouteOutput.append(contentsOf: lines)

                    // Parse each line into a hop
                    for line in lines {
                        if let hop = DiagnosticService.parseTracerouteLine(line) {
                            self.tracerouteHops.append(hop)
                        }
                    }
                }
            },
            onComplete: { [weak self] status in
                Task { @MainActor in
                    guard let self else { return }
                    self.isTracing = false
                    self.tracerouteOutput.append(status == 0 ? "--- Terminé ---" : "--- Terminé (code \(status)) ---")
                    self.tracerouteProcess = nil
                }
            }
        )
    }

    func stopTraceroute() {
        (tracerouteProcess?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        tracerouteProcess?.terminate()
        tracerouteProcess = nil
        isTracing = false
        tracerouteOutput.append("--- Annulé ---")
    }

    // MARK: - DNS actions

    func performDNSLookup() {
        guard !isLookingUp else { return }
        let host = dnsHost.trimmingCharacters(in: .whitespaces)
        guard DiagnosticService.isValidHost(host) else { return }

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
