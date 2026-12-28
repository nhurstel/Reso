import Foundation
import Network

// MARK: - ScanCounter (compteur thread-safe pour la progression)

actor ScanCounter {
    private var count = 0

    func increment() -> Int {
        count += 1
        return count
    }
}

// MARK: - LANScannerService
// Découverte d'hôtes sur le réseau local : ping sweep, ARP, hostname, Bonjour.
// Pas besoin de privilèges root.

enum LANScannerService {

    // MARK: - IP Range Calculation

    /// Calcule toutes les adresses IP hôtes dans le sous-réseau.
    /// Retourne un tableau vide si le sous-réseau est trop grand (> /22 = 1024 hôtes)
    /// ou si les paramètres sont invalides.
    static func calculateIPRange(ip: String, mask: String) -> [String] {
        guard IPValidator.isValidIPv4(ip), IPValidator.isValidIPv4(mask) else { return [] }

        let prefix = IPValidator.prefixLength(from: mask)
        guard prefix >= 22 else {
            ResoLogger.scanner.warning("Sous-réseau trop large : /\(prefix) — maximum /22")
            return []
        }

        let ipNum = ipToUInt32(ip)
        let maskNum = ipToUInt32(mask)
        let network = ipNum & maskNum
        let broadcast = network | ~maskNum

        // Exclure l'adresse réseau et le broadcast
        guard broadcast > network + 1 else { return [] }

        var result: [String] = []
        result.reserveCapacity(Int(broadcast - network - 1))
        for addr in (network + 1)..<broadcast {
            result.append(uint32ToIP(addr))
        }
        return result
    }

    /// Convertit une adresse IPv4 en UInt32.
    static func ipToUInt32(_ ip: String) -> UInt32 {
        let parts = ip.split(separator: ".").compactMap { UInt32($0) }
        guard parts.count == 4 else { return 0 }
        return (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3]
    }

    /// Convertit un UInt32 en adresse IPv4 string.
    static func uint32ToIP(_ value: UInt32) -> String {
        "\(value >> 24 & 0xFF).\(value >> 16 & 0xFF).\(value >> 8 & 0xFF).\(value & 0xFF)"
    }

    // MARK: - Ping Sweep

    /// Ping toutes les IPs avec concurrence limitée.
    /// Appelle onHostFound(ip, responseTimeMs) pour chaque hôte qui répond.
    /// Appelle onProgress(scanned, total) pour la progression.
    static func pingSweep(
        ips: [String],
        concurrency: Int = 50,
        onHostFound: @escaping @Sendable (String, Double) -> Void,
        onProgress: @escaping @Sendable (Int, Int) -> Void
    ) async {
        let total = ips.count
        let counter = ScanCounter()

        await withTaskGroup(of: Void.self) { group in
            var launched = 0

            for ip in ips {
                if Task.isCancelled { break }
                // Limiter la concurrence
                if launched >= concurrency {
                    _ = await group.next()
                }
                launched += 1

                group.addTask {
                    if let ms = await Self.pingSingle(ip: ip) {
                        onHostFound(ip, ms)
                    }
                    let current = await counter.increment()
                    onProgress(current, total)
                }
            }
        }
    }

    /// Ping un seul hôte. Retourne le temps de réponse en ms, ou nil si non joignable.
    static func pingSingle(ip: String) async -> Double? {
        guard let output = try? await ProcessRunner.run("/sbin/ping", ["-n", "-c", "1", "-t", "1", ip], timeout: 3),
              output.succeeded else { return nil }
        return parseRTT(from: output.stdout)
    }

    /// Extrait le RTT depuis la sortie ping : "time=1.234 ms"
    static func parseRTT(from output: String) -> Double? {
        guard let range = output.range(of: #"time[=<](\d+\.?\d*)"#, options: .regularExpression) else {
            return nil
        }
        let match = String(output[range])
        // Enlever "time=" ou "time<"
        let numStr = match.replacingOccurrences(of: "time=", with: "")
            .replacingOccurrences(of: "time<", with: "")
        return Double(numStr)
    }

    // MARK: - ARP Table

    /// Lit la table ARP d'une interface. `-n` : pas de résolution de nom, qui bloquait plusieurs secondes.
    static func readARPTable(interface: String? = nil) async -> [(ip: String, mac: String, hostname: String?)] {
        do {
            let output = try await ProcessRunner.run("/usr/sbin/arp", ["-an"], timeout: 5)
            return parseARPOutput(output.stdout, filterInterface: interface)
        } catch {
            ResoLogger.scanner.error("Erreur lecture ARP : \(error.localizedDescription)")
            return []
        }
    }

    /// Parse la sortie de `arp -a`.
    /// Format : "hostname (IP) at MAC on interface ifscope [type]"
    /// ou      "? (IP) at MAC on interface ifscope [type]"
    static func parseARPOutput(_ output: String, filterInterface: String? = nil) -> [(ip: String, mac: String, hostname: String?)] {
        var results: [(ip: String, mac: String, hostname: String?)] = []

        for line in output.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            // Extraire IP entre parenthèses
            guard let openParen = trimmed.firstIndex(of: "("),
                  let closeParen = trimmed.firstIndex(of: ")") else { continue }

            let ip = String(trimmed[trimmed.index(after: openParen)..<closeParen])
            guard IPValidator.isValidIPv4(ip) else { continue }

            // Extraire hostname avant la parenthèse
            let hostnameRaw = String(trimmed[trimmed.startIndex..<openParen])
                .trimmingCharacters(in: .whitespaces)
            let hostname: String? = (hostnameRaw == "?" || hostnameRaw.isEmpty) ? nil : hostnameRaw

            // Extraire MAC après "at "
            guard let atRange = trimmed.range(of: " at ") else { continue }
            let afterAt = String(trimmed[atRange.upperBound...])
            let macCandidate = afterAt.components(separatedBy: " ").first ?? ""

            // Vérifier que c'est une MAC valide (pas "(incomplete)")
            guard macCandidate.contains(":"), macCandidate.count >= 11 else { continue }

            // Filtrer par interface si demandé
            if let iface = filterInterface {
                // Comparer le nom entier : « en1 » est aussi le début de « en10 ».
                let name = trimmed.range(of: " on ").map { trimmed[$0.upperBound...].prefix { $0 != " " } }
                guard name.map(String.init) == iface else { continue }
            }

            results.append((ip: ip, mac: macCandidate, hostname: hostname))
        }

        return results
    }

    // MARK: - Hostname Resolution (forward : nom.local → IP)

    /// Collecte les services Bonjour pendant le timeout et retourne les paires (name, type).
    /// Thread-safe via NSLock — les doublons sont filtrés.
    static func discoverBonjourServiceNames(
        timeout: TimeInterval = 5.0
    ) async -> [(name: String, type: String)] {
        final class Bag: @unchecked Sendable {
            private var items: [(String, String)] = []
            private let lock = NSLock()
            func add(_ name: String, _ type: String) {
                lock.withLock {
                    guard !items.contains(where: { $0.0 == name && $0.1 == type }) else { return }
                    items.append((name, type))
                }
            }
            func all() -> [(String, String)] { lock.withLock { items } }
        }
        let bag = Bag()
        await discoverBonjourServices(
            timeout: timeout,
            onServiceFound: { name, type in bag.add(name, type) }
        )
        return bag.all().map { (name: $0.0, type: $0.1) }
    }

    /// Résout un nom de service Bonjour vers l'IP correspondante via mDNS forward lookup.
    /// Normalise le nom de service en hostname .local (espaces → tirets, non-ASCII supprimés).
    /// Retourne nil si la résolution échoue ou si l'IP est loopback (machine locale).
    static func resolveServiceToIP(_ name: String) async -> String? {
        let hostname = serviceNameToLocalHostname(name) + ".local"
        guard !hostname.hasPrefix(".") else { return nil }
        return await offCooperativePool { resolveForward(hostname) }
    }

    /// Nom publié par le DNS local pour une adresse, s'il existe.
    static func reverseLookup(_ ip: String) async -> String? {
        await offCooperativePool {
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            guard inet_pton(AF_INET, ip, &address.sin_addr) == 1 else { return nil }
            var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let status = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    getnameinfo($0, socklen_t(MemoryLayout<sockaddr_in>.size), &name, socklen_t(name.count), nil, 0, NI_NAMEREQD)
                }
            }
            return status == 0 ? String(cString: name) : nil
        }
    }

    /// `getaddrinfo` et `getnameinfo` peuvent bloquer plusieurs secondes :
    /// ne pas immobiliser un thread de Swift Concurrency.
    private static func offCooperativePool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(returning: work()) }
        }
    }

    /// Normalise un nom de service mDNS en hostname DNS valide.
    /// Ex: "Freebox Server" → "Freebox-Server"
    /// Ex: "MacBook Pro Nathan 🦔" → "MacBook-Pro-Nathan"
    static func serviceNameToLocalHostname(_ name: String) -> String {
        let allowed = CharacterSet.letters.union(.decimalDigits).union(CharacterSet(charactersIn: " -"))
        let filtered = String(name.unicodeScalars.filter { allowed.contains($0) }.map { Character($0) })
        return filtered
            .components(separatedBy: " ")
            .filter { !$0.isEmpty }
            .joined(separator: "-")
    }

    /// Forward lookup synchrone : hostname.local → IPv4 via le resolver système (mDNS-aware).
    private static func resolveForward(_ hostname: String) -> String? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM

        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(hostname, nil, &hints, &res) == 0, let info = res else { return nil }
        defer { freeaddrinfo(res) }

        var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        var addr = sockaddr_in()
        memcpy(&addr, info.pointee.ai_addr, Int(info.pointee.ai_addrlen))
        inet_ntop(AF_INET, &addr.sin_addr, &ipBuf, socklen_t(INET_ADDRSTRLEN))

        let ip = String(cString: ipBuf)
        // Ignorer loopback (c'est la machine locale)
        return (ip.isEmpty || ip.hasPrefix("127.")) ? nil : ip
    }

    // MARK: - Bonjour / mDNS Discovery

    /// Découvre les services Bonjour sur le réseau local via NWBrowser.
    /// Appelle onServiceFound(name, type) pour chaque service trouvé.
    static func discoverBonjourServices(
        timeout: TimeInterval = 5.0,
        onServiceFound: @escaping @Sendable (String, String) -> Void
    ) async {
        let serviceTypes = [
            "_http._tcp", "_ssh._tcp", "_smb._tcp",
            "_printer._tcp", "_ipp._tcp", "_airplay._tcp",
            "_raop._tcp", "_homekit._tcp"
        ]

        await withTaskGroup(of: Void.self) { group in
            for serviceType in serviceTypes {
                group.addTask {
                    await Self.browseSingleService(
                        type: serviceType,
                        timeout: timeout,
                        onServiceFound: onServiceFound
                    )
                }
            }
        }
    }

    /// Browse un seul type de service Bonjour pendant la durée du timeout.
    private static func browseSingleService(
        type: String,
        timeout: TimeInterval,
        onServiceFound: @escaping @Sendable (String, String) -> Void
    ) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let descriptor = NWBrowser.Descriptor.bonjour(type: type, domain: "local.")
            let browser = NWBrowser(for: descriptor, using: .tcp)

            browser.browseResultsChangedHandler = { results, _ in
                for result in results {
                    if case .service(let name, let type, _, _) = result.endpoint {
                        onServiceFound(name, type)
                    }
                }
            }

            browser.start(queue: .global(qos: .userInitiated))

            // Arrêter après le timeout
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                browser.cancel()
                continuation.resume()
            }
        }
    }
}
