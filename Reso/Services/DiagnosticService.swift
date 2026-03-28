import Foundation

// MARK: - DiagnosticService
// Exécute les outils de diagnostic réseau (ping, DNS lookup, IP externe).
// Pas besoin de privilèges root — exécution directe via Process().

enum DiagnosticService {

    // MARK: - Ping

    /// Exécute un ping vers le host et appelle onLine pour chaque ligne de sortie (streaming).
    /// Retourne le Process handle pour pouvoir l'annuler.
    @discardableResult
    static func ping(
        host: String,
        count: Int = 10,
        onLine: @escaping @Sendable (String) -> Void,
        onComplete: @escaping @Sendable (Int32) -> Void
    ) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/ping")
        process.arguments = ["-c", "\(count)", host]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            if let text = String(data: data, encoding: .utf8) {
                onLine(text)
            }
        }

        process.terminationHandler = { proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            onComplete(proc.terminationStatus)
        }

        do {
            try process.run()
            ResoLogger.diagnostic.info("Ping démarré vers \(host) (x\(count))")
        } catch {
            onLine("Erreur : \(error.localizedDescription)")
            onComplete(-1)
            ResoLogger.diagnostic.error("Ping échoué : \(error.localizedDescription)")
        }

        return process
    }

    // MARK: - DNS Lookup

    /// Exécute un dig vers le host et retourne la sortie complète.
    static func dnsLookup(host: String, recordType: String = "A") async -> String {
        ResoLogger.diagnostic.info("DNS lookup : \(host) \(recordType)")

        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/dig")
            process.arguments = [host, recordType, "+short", "+time=5", "+tries=2"]

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            process.terminationHandler = { _ in
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                if output.isEmpty {
                    ResoLogger.diagnostic.debug("DNS lookup vide pour \(host)")
                    continuation.resume(returning: "Aucun résultat")
                } else {
                    ResoLogger.diagnostic.debug("DNS lookup OK : \(output.prefix(100))")
                    continuation.resume(returning: output)
                }
            }

            do {
                try process.run()
            } catch {
                ResoLogger.diagnostic.error("DNS lookup échoué : \(error.localizedDescription)")
                continuation.resume(returning: "Erreur : \(error.localizedDescription)")
            }
        }
    }

    // MARK: - External IP

    /// Récupère l'adresse IP publique via un service HTTPS.
    static func fetchExternalIP() async -> String {
        ResoLogger.diagnostic.info("Récupération de l'IP externe")

        guard let url = URL(string: "https://api.ipify.org?format=json") else {
            return "Erreur : URL invalide"
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                ResoLogger.diagnostic.error("IP externe : HTTP \(code)")
                return "Erreur HTTP : \(code)"
            }
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: String],
               let ip = json["ip"] {
                ResoLogger.diagnostic.info("IP externe : \(ip)")
                return ip
            }
            return String(data: data, encoding: .utf8) ?? "Erreur de décodage"
        } catch {
            ResoLogger.diagnostic.error("IP externe échoué : \(error.localizedDescription)")
            return "Erreur : \(error.localizedDescription)"
        }
    }

    // MARK: - Traceroute

    /// Exécute un traceroute vers le host et appelle onLine pour chaque ligne de sortie (streaming).
    /// Retourne le Process handle pour pouvoir l'annuler.
    @discardableResult
    static func traceroute(
        host: String,
        maxHops: Int = 30,
        onLine: @escaping @Sendable (String) -> Void,
        onComplete: @escaping @Sendable (Int32) -> Void
    ) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/traceroute")
        process.arguments = ["-m", "\(maxHops)", "-w", "3", host]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            if let text = String(data: data, encoding: .utf8) {
                onLine(text)
            }
        }

        process.terminationHandler = { proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            onComplete(proc.terminationStatus)
        }

        do {
            try process.run()
            ResoLogger.diagnostic.info("Traceroute démarré vers \(host) (max \(maxHops) hops)")
        } catch {
            onLine("Erreur : \(error.localizedDescription)")
            onComplete(-1)
            ResoLogger.diagnostic.error("Traceroute échoué : \(error.localizedDescription)")
        }

        return process
    }

    /// Parse une ligne traceroute en TracerouteHop.
    static func parseTracerouteLine(_ line: String) -> TracerouteHop? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("traceroute") else { return nil }

        // Format: " 1  gateway (192.168.1.1)  1.234 ms  1.456 ms  1.789 ms"
        // Or:     " 1  * * *"
        let parts = trimmed.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard let hopNumber = Int(parts.first ?? "") else { return nil }

        let isTimeout = parts.contains("*") && !parts.contains("ms")

        if isTimeout {
            return TracerouteHop(number: hopNumber, hostname: nil, ip: nil, latencies: [], isTimeout: true)
        }

        // Extract hostname and IP
        var hostname: String?
        var ip: String?
        var latencies: [Double] = []

        var i = 1
        while i < parts.count {
            let part = parts[i]
            if part.hasPrefix("(") && part.hasSuffix(")") {
                ip = String(part.dropFirst().dropLast())
                i += 1
            } else if part == "ms" {
                // Previous part was a latency value
                if i > 1, let lat = Double(parts[i - 1]) {
                    if !latencies.contains(lat) {
                        latencies.append(lat)
                    }
                }
                i += 1
            } else if part == "*" {
                i += 1
            } else if Double(part) != nil {
                // Latency number, will be captured when "ms" follows
                i += 1
            } else {
                // Hostname
                if hostname == nil {
                    hostname = part
                }
                i += 1
            }
        }

        return TracerouteHop(
            number: hopNumber,
            hostname: hostname,
            ip: ip,
            latencies: latencies,
            isTimeout: latencies.isEmpty && ip == nil
        )
    }

    // MARK: - Input Validation

    /// Vérifie qu'un host ne contient pas de métacaractères shell.
    static func isValidHost(_ host: String) -> Bool {
        let forbidden: Set<Character> = [";", "|", "&", "`", "$", "(", ")", "{", "}", "<", ">", "\n", "\r"]
        return !host.isEmpty && !host.contains(where: { forbidden.contains($0) })
    }
}
