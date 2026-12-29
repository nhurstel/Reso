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
        case externalIP = "Adresse publique"
        case speedTest  = "Débit"

        var id: String { rawValue }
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
    /// Réponse reçue, vide si aucun enregistrement n'existe. Nil avant la première requête.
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

    private static let invalidHost = "Hôte invalide. Saisir un nom de domaine ou une adresse IP."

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
        "\(tool) terminé à \(Measure.time(Date()))" + (status == 0 ? "" : ", code \(status)")
    }

    private static func stopped(_ tool: String) -> String {
        "\(tool) arrêté à \(Measure.time(Date()))"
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
        // Les enregistrements de service (_dmarc, _sip._tcp) contiennent des soulignés.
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
                dnsFailure = "Requête DNS impossible : \(error.localizedDescription)"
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
                externalIPError = "Adresse non reçue : \(error.localizedDescription) Vérifier la connexion, puis recommencer."
            }
            isFetchingIP = false
        }
    }
}
