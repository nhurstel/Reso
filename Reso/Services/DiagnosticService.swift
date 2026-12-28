import Foundation

// MARK: - DiagnosticService
// Exécute les outils de diagnostic réseau (ping, DNS lookup, IP externe).
// Pas besoin de privilèges root — exécution via ProcessRunner.

enum DiagnosticService {

    // MARK: - Ping

    /// Sortie de ping, ligne par ligne. Annuler la tâche qui la lit arrête la commande.
    static func ping(host: String, count: Int = 10) -> AsyncStream<ProcessEvent> {
        ResoLogger.diagnostic.info("Ping vers \(host) (x\(count))")
        let tool = IPValidator.isValidIPv6(host) ? "/sbin/ping6" : "/sbin/ping"
        return ProcessRunner.stream(tool, ["-c", "\(count)", host])
    }

    // MARK: - DNS Lookup

    /// Exécute un dig vers le host et retourne la sortie complète.
    static func dnsLookup(host: String, recordType: String = "A") async -> String {
        ResoLogger.diagnostic.info("DNS lookup : \(host) \(recordType)")
        // Un PTR se demande sur le nom inversé ; `-x` le construit à partir de l'adresse.
        let query = recordType == "PTR" && IPValidator.isValidIP(host) ? ["-x", host] : [host, recordType]
        do {
            let output = try await ProcessRunner.run("/usr/bin/dig", query + ["+short", "+time=5", "+tries=2"], timeout: 15)
            return output.message.isEmpty ? "Aucun résultat" : output.message
        } catch {
            ResoLogger.diagnostic.error("DNS lookup échoué : \(error.localizedDescription)")
            return "Erreur : \(error.localizedDescription)"
        }
    }

    // MARK: - External IP

    /// Récupère l'adresse IP publique via un service HTTPS.
    static func fetchExternalIP() async -> String {
        ResoLogger.diagnostic.info("Récupération de l'IP externe")

        guard let url = URL(string: "https://api.ipify.org?format=json") else {
            return "Erreur : URL invalide"
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                ResoLogger.diagnostic.error("IP externe : HTTP \(code)")
                return "Erreur HTTP : \(code)"
            }
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: String],
               let ip = json["ip"] {
                ResoLogger.diagnostic.info("IP externe : \(ip)")
                return ip
            }
            return String(data: data, encoding: .utf8) ?? "Erreur : réponse illisible"
        } catch {
            ResoLogger.diagnostic.error("IP externe échoué : \(error.localizedDescription)")
            return "Erreur : \(error.localizedDescription)"
        }
    }

    // MARK: - Traceroute

    /// Sortie de traceroute, ligne par ligne. Annuler la tâche qui la lit arrête la commande.
    static func traceroute(host: String, maxHops: Int = 30) -> AsyncStream<ProcessEvent> {
        ResoLogger.diagnostic.info("Traceroute vers \(host) (max \(maxHops) sauts)")
        let tool = IPValidator.isValidIPv6(host) ? "/usr/sbin/traceroute6" : "/usr/sbin/traceroute"
        return ProcessRunner.stream(tool, ["-m", "\(maxHops)", "-w", "3", host])
    }

    // MARK: - Input Validation

    /// Nom de domaine ou adresse IP. Refuse ce qu'une commande lirait comme une option (`-f`, `@serveur`, `+trace`).
    static func isValidHost(_ host: String) -> Bool { ProfileValidator.isValidHost(host) }
}
