import Foundation
import Combine

// MARK: - DiagnosticViewModel

@MainActor
final class DiagnosticViewModel: ObservableObject {

    // MARK: - Tab selection

    enum DiagnosticTab: CaseIterable, Identifiable {
        case ping, traceroute, dns, externalIP, speedTest

        var id: Self { self }

        var label: String {
            switch self {
            case .ping:       return "Ping"
            case .traceroute: return "Traceroute"
            case .dns:        return String(localized: "DNS Lookup")
            case .externalIP: return String(localized: "Public Address")
            case .speedTest:  return String(localized: "Speed")
            }
        }
    }

    @Published var selectedTab: DiagnosticTab = .ping

    // MARK: - Ping state

    @Published var pingHost: String = "8.8.8.8" { didSet { pingError = nil } }
    @Published var pingCount: Int = 10
    @Published var pingOutput: [String] = []
    @Published private(set) var pingError: String?
    @Published var isPinging: Bool = false
    private var pingTask: Task<Void, Never>?

    // MARK: - DNS state

    @Published var dnsHost: String = "" { didSet { dnsHostError = nil } }
    @Published var dnsRecordType: String = "A"
    /// Answer received, empty if no record exists. Nil before the first query.
    @Published var dnsResult: String?
    @Published private(set) var dnsHostError: String?
    @Published private(set) var dnsFailure: String?
    @Published var isLookingUp: Bool = false

    static let recordTypes = ["A", "AAAA", "MX", "NS", "CNAME", "TXT", "SOA", "PTR"]

    // MARK: - Traceroute state

    @Published var tracerouteHost: String = "8.8.8.8" { didSet { tracerouteError = nil } }
    @Published var tracerouteMaxHops: Int = 30
    @Published var tracerouteOutput: [String] = []
    @Published var tracerouteHops: [TracerouteHop] = []
    @Published private(set) var tracerouteError: String?
    @Published var isTracing: Bool = false
    private var tracerouteTask: Task<Void, Never>?

    // MARK: - External IP state

    @Published var externalIP: String = ""
    @Published private(set) var externalIPDate: Date?
    @Published private(set) var externalIPError: String?
    @Published var isFetchingIP: Bool = false

    // MARK: - Ping actions

    private static let invalidHost = String(localized: "Invalid host. Enter a domain name or an IP address.")

    func startPing() {
        guard !isPinging else { return }
        let host = pingHost.trimmed
        guard DiagnosticService.isValidHost(host) else { pingError = Self.invalidHost; return }

        isPinging = true
        pingOutput = []
        pingTask = Task {
            for await event in DiagnosticService.ping(host: host, count: pingCount) {
                guard !Task.isCancelled else { return }
                switch event {
                case .line(let line): if !line.isEmpty { pingOutput.append(line) }
                case .exit(let status): pingOutput.append(Self.ending("Ping", status))
                }
            }
            if !Task.isCancelled { isPinging = false }
        }
    }

    func stopPing() {
        guard isPinging else { return }
        pingTask?.cancel()
        isPinging = false
        pingOutput.append(Self.stopped("Ping"))
    }

    private static func ending(_ tool: String, _ status: Int32) -> String {
        String(localized: "\(tool) finished at \(Measure.time(Date()))") + (status == 0 ? "" : ", code \(status)")
    }

    private static func stopped(_ tool: String) -> String {
        String(localized: "\(tool) stopped at \(Measure.time(Date()))")
    }

    // MARK: - Traceroute actions

    func startTraceroute() {
        guard !isTracing else { return }
        let host = tracerouteHost.trimmed
        guard DiagnosticService.isValidHost(host) else { tracerouteError = Self.invalidHost; return }

        isTracing = true
        tracerouteHops = []
        tracerouteOutput = []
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
                    tracerouteOutput.append(Self.ending("Traceroute", status))
                }
            }
            if !Task.isCancelled { isTracing = false }
        }
    }

    func stopTraceroute() {
        guard isTracing else { return }
        tracerouteTask?.cancel()
        isTracing = false
        tracerouteOutput.append(Self.stopped("Traceroute"))
    }

    // MARK: - DNS actions

    func performDNSLookup() {
        guard !isLookingUp else { return }
        // Service records (_dmarc, _sip._tcp) contain underscores.
        let host = dnsHost.trimmed
        guard DiagnosticService.isValidHost(host.replacingOccurrences(of: "_", with: "")) else {
            dnsHostError = Self.invalidHost
            return
        }

        isLookingUp = true
        dnsResult = nil
        dnsFailure = nil

        Task {
            do {
                dnsResult = try await DiagnosticService.dnsLookup(host: host, recordType: dnsRecordType)
            } catch {
                dnsFailure = String(localized: "DNS query failed: \(error.localizedDescription)")
            }
            isLookingUp = false
        }
    }

    // MARK: - External IP actions

    func fetchExternalIP() {
        guard !isFetchingIP else { return }
        isFetchingIP = true
        externalIPError = nil

        Task {
            do {
                externalIP = try await DiagnosticService.fetchExternalIP()
                externalIPDate = Date()
            } catch {
                externalIP = ""
                externalIPError = String(localized: "Address not received: \(error.localizedDescription) Check the connection, then try again.")
            }
            isFetchingIP = false
        }
    }
}
