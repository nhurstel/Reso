import Foundation

// MARK: - DiagnosticService
// Runs the network diagnostic tools (ping, DNS lookup, public IP).
// No root privileges needed: everything runs through ProcessRunner.

enum DiagnosticService {

    // MARK: - Ping

    /// Output of ping, line by line. Cancelling the task that reads it stops the command.
    static func ping(host: String, count: Int = 10) -> AsyncStream<ProcessEvent> {
        ResoLogger.diagnostic.info("Ping \(host) (x\(count))")
        let tool = IPValidator.isValidIPv6(host) ? "/sbin/ping6" : "/sbin/ping"
        return ProcessRunner.stream(tool, ["-c", "\(count)", host])
    }

    // MARK: - DNS Lookup

    /// Answer from `dig`, empty if no record exists.
    static func dnsLookup(host: String, recordType: String = "A") async throws -> String {
        ResoLogger.diagnostic.info("DNS lookup: \(host) \(recordType)")
        // A PTR is queried on the reversed name; `-x` builds it from the address.
        let query = recordType == "PTR" && IPValidator.isValidIP(host) ? ["-x", host] : [host, recordType]
        do {
            return try await ProcessRunner.run(
                "/usr/bin/dig", query + ["+short", "+time=5", "+tries=2"], timeout: 15).message
        } catch {
            ResoLogger.diagnostic.error("DNS lookup failed: \(error.localizedDescription)")
            throw error
        }
    }

    // MARK: - External IP

    /// Gets the public IP address from an HTTPS service.
    static func fetchExternalIP() async throws -> String {
        ResoLogger.diagnostic.info("Fetching the public IP address")
        guard let url = URL(string: "https://api.ipify.org?format=json") else { throw URLError(.badURL) }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: String]
            guard let ip = json?["ip"], IPValidator.isValidIP(ip) else { throw URLError(.cannotParseResponse) }
            ResoLogger.diagnostic.info("Public IP address: \(ip)")
            return ip
        } catch {
            ResoLogger.diagnostic.error("Public IP address failed: \(error.localizedDescription)")
            throw error
        }
    }

    // MARK: - Traceroute

    /// Output of traceroute, line by line. Cancelling the task that reads it stops the command.
    static func traceroute(host: String, maxHops: Int = 30) -> AsyncStream<ProcessEvent> {
        ResoLogger.diagnostic.info("Traceroute to \(host) (max \(maxHops) hops)")
        let tool = IPValidator.isValidIPv6(host) ? "/usr/sbin/traceroute6" : "/usr/sbin/traceroute"
        return ProcessRunner.stream(tool, ["-m", "\(maxHops)", "-w", "3", host])
    }

    // MARK: - Input Validation

    /// Domain name or IP address. Refuses what a command would read as an option (`-f`, `@server`, `+trace`).
    static func isValidHost(_ host: String) -> Bool { ProfileValidator.isValidHost(host) }
}
