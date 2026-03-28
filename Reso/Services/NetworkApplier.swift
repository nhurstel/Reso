import Foundation
import SystemConfiguration

// MARK: - ExecutionMode

/// Mode d'exécution des commandes réseau privilégiées.
/// Résolu automatiquement : sudo NOPASSWD > osascript.
enum ExecutionMode: String {
    case sudo      = "sudo (NOPASSWD)"
    case osascript = "osascript (prompt admin)"
}

// MARK: - NetworkApplier
// Applique les profils réseau via :
// 1. sudo NOPASSWD via /etc/sudoers.d/reso — zéro prompt après setup initial
// 2. Fallback osascript — prompt admin à chaque application

@MainActor
final class NetworkApplier {

    /// Mode d'exécution actuellement utilisé.
    private(set) var currentMode: ExecutionMode = .osascript

    /// Cache le résultat de la validation sudo pour éviter de re-tester à chaque appel.
    private var sudoValidated: Bool = false

    /// Cache BSD name → service name pour éviter d'exécuter SCPreferences à chaque application.
    private var serviceNameCache: [String: String] = [:]

    /// Exécuteur injectable — production par défaut, mock dans les tests.
    private let executor: NetworkSetupExecutor

    init(executor: NetworkSetupExecutor = RealNetworkSetupExecutor()) {
        self.executor = executor
    }

    // MARK: - Apply

    func apply(_ profile: NetworkProfile) async throws {
        // Résoudre le nom de service réseau (networksetup attend un service name, pas un BSD name)
        let serviceName = cachedServiceName(forBSD: profile.interfaceName, displayName: profile.interfaceDisplayName)

        ResoLogger.log(ResoLogger.apply, category: "apply", level: .info, "Application du profil '\(profile.name)' sur \(serviceName) (\(profile.interfaceName))")

        // Validation sémantique des champs réseau avant toute exécution shell
        try validateSearchDomains(profile.searchDomains)
        try validateProxySettings(profile.proxy)

        let mode = await resolveExecutionMode()

        // 1. Configurer IPv4
        switch profile.ipMode {
        case .dhcp:
            try await runNetworkSetup(
                command: "-setdhcp",
                arguments: [serviceName],
                mode: mode
            )

        case .staticIP:
            guard IPValidator.isValidIPv4(profile.ipAddress) else {
                throw AppError.invalidProfile("Adresse IP invalide : \(profile.ipAddress)")
            }
            guard IPValidator.isValidIPv4(profile.subnetMask) else {
                throw AppError.invalidProfile("Masque de sous-réseau invalide : \(profile.subnetMask)")
            }

            var args = [serviceName, profile.ipAddress, profile.subnetMask]
            if !profile.gateway.isEmpty, IPValidator.isValidIPv4(profile.gateway) {
                args.append(profile.gateway)
            }

            try await runNetworkSetup(
                command: "-setmanual",
                arguments: args,
                mode: mode
            )
        }

        // 2. Configurer DNS
        if !profile.dnsServers.isEmpty {
            let validDNS = profile.dnsServers.filter { IPValidator.isValidIPv4($0) || IPValidator.isValidIPv6($0) }
            if !validDNS.isEmpty {
                try await runNetworkSetup(
                    command: "-setdnsservers",
                    arguments: [serviceName] + validDNS,
                    mode: mode
                )
            }
        }

        // 2b. Configurer Search Domains
        if !profile.searchDomains.isEmpty {
            try await runNetworkSetup(
                command: "-setsearchdomains",
                arguments: [serviceName] + profile.searchDomains,
                mode: mode
            )
        } else {
            try await runNetworkSetup(
                command: "-setsearchdomains",
                arguments: [serviceName, "empty"],
                mode: mode
            )
        }

        // 3. Configurer IPv6
        switch profile.ipv6Mode {
        case .automatic:
            try await runNetworkSetup(
                command: "-setv6automatic",
                arguments: [serviceName],
                mode: mode
            )
        case .disabled:
            try await runNetworkSetup(
                command: "-setv6off",
                arguments: [serviceName],
                mode: mode
            )
        case .manual:
            guard IPValidator.isValidIPv6(profile.ipv6Address) else {
                throw AppError.invalidProfile("Adresse IPv6 invalide : \(profile.ipv6Address)")
            }
            guard let prefixLen = Int(profile.ipv6PrefixLength), prefixLen >= 1, prefixLen <= 128 else {
                throw AppError.invalidProfile("Longueur de préfixe IPv6 invalide : \(profile.ipv6PrefixLength)")
            }
            try await runNetworkSetup(
                command: "-setv6manual",
                arguments: [serviceName, profile.ipv6Address, profile.ipv6PrefixLength],
                mode: mode
            )
        }

        // 4. Configurer Proxy
        try await applyProxy(profile.proxy, interface: serviceName, mode: mode)

        ResoLogger.log(ResoLogger.apply, category: "apply", level: .info, "Profil '\(profile.name)' appliqué avec succès via \(mode.rawValue)")
    }

    // MARK: - Proxy Validation

    /// Pattern RFC-compliant pour un label DNS ou une adresse IP.
    /// Accepte : lettres, chiffres, tirets internes — longueur 1-63 par segment.
    private static let domainSegmentPattern =
        "[a-zA-Z0-9]([a-zA-Z0-9\\-]{0,61}[a-zA-Z0-9])?"

    /// Regex complète pour un nom de domaine ou une adresse IP (sans wildcard).
    private static let domainRegex: NSRegularExpression = {
        let pattern = "^\(domainSegmentPattern)(\\.\(domainSegmentPattern))*$"
        // swiftlint:disable:next force_try
        return try! NSRegularExpression(pattern: pattern)
    }()

    /// Regex pour un domaine de bypass avec wildcard optionnel de premier niveau (ex: *.example.com).
    private static let bypassDomainRegex: NSRegularExpression = {
        let segment = domainSegmentPattern
        let plain   = "\(segment)(\\.\(segment))*"
        let cidr    = "\(segment)(\\.\(segment))*/[0-9]{1,3}"
        let wildcard = "\\*\\.\(segment)(\\.\(segment))*"
        let pattern = "^(\(wildcard)|\(cidr)|\(plain))$"
        // swiftlint:disable:next force_try
        return try! NSRegularExpression(pattern: pattern)
    }()

    /// Valide les search domains DNS d'un profil avant toute exécution shell.
    /// - Throws: `AppError.invalidProfile` si un domaine est invalide.
    func validateSearchDomains(_ domains: [String]) throws {
        for domain in domains {
            guard isValidDomain(domain) else {
                throw AppError.invalidProfile(
                    "Domaine de recherche invalide : \(domain)"
                )
            }
        }
    }

    /// Valide les champs proxy sensibles d'un profil avant toute exécution shell.
    /// - Throws: `AppError.invalidProfile` si une règle est violée.
    func validateProxySettings(_ proxy: ProxyConfig) throws {
        // 1. PAC URL — schéma http ou https uniquement
        if proxy.hasPAC {
            let urlString = proxy.pacURL.trimmingCharacters(in: .whitespaces)
            guard let url = URL(string: urlString),
                  let scheme = url.scheme?.lowercased(),
                  (scheme == "http" || scheme == "https"),
                  url.host != nil
            else {
                throw AppError.invalidProfile(
                    "URL PAC invalide (schéma http/https requis) : \(proxy.pacURL)"
                )
            }
        }

        // 2. Bypass Domains
        if proxy.hasBypass {
            let domains = proxy.bypassDomains
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            for domain in domains {
                guard isValidBypassDomain(domain) else {
                    throw AppError.invalidProfile(
                        "Domaine de bypass invalide : \(domain)"
                    )
                }
            }
        }
    }

    /// Retourne `true` si `domain` est un nom de domaine ou une adresse IP valide.
    private func isValidDomain(_ domain: String) -> Bool {
        guard !domain.isEmpty else { return false }
        let range = NSRange(domain.startIndex..., in: domain)
        return Self.domainRegex.firstMatch(in: domain, range: range) != nil
    }

    /// Retourne `true` si `domain` est un domaine de bypass valide
    /// (domaine simple, CIDR, ou wildcard `*.example.com`).
    private func isValidBypassDomain(_ domain: String) -> Bool {
        guard !domain.isEmpty else { return false }
        let range = NSRange(domain.startIndex..., in: domain)
        return Self.bypassDomainRegex.firstMatch(in: domain, range: range) != nil
    }

    // MARK: - Proxy

    /// Applique la configuration proxy sur l'interface.
    private func applyProxy(_ proxy: ProxyConfig, interface: String, mode: ExecutionMode) async throws {
        if proxy.isEnabled {
            // HTTP Proxy
            if proxy.hasHTTP {
                try await runNetworkSetup(
                    command: "-setwebproxy",
                    arguments: [interface, proxy.httpHost, proxy.httpPort, "on"],
                    mode: mode
                )
            } else {
                try await runNetworkSetup(
                    command: "-setwebproxystate",
                    arguments: [interface, "off"],
                    mode: mode
                )
            }

            // HTTPS Proxy
            if proxy.hasHTTPS {
                try await runNetworkSetup(
                    command: "-setsecurewebproxy",
                    arguments: [interface, proxy.effectiveHTTPSHost, proxy.effectiveHTTPSPort, "on"],
                    mode: mode
                )
            } else {
                try await runNetworkSetup(
                    command: "-setsecurewebproxystate",
                    arguments: [interface, "off"],
                    mode: mode
                )
            }

            // SOCKS Proxy
            if proxy.hasSOCKS {
                try await runNetworkSetup(
                    command: "-setsocksfirewallproxy",
                    arguments: [interface, proxy.socksHost, proxy.socksPort, "on"],
                    mode: mode
                )
            } else {
                try await runNetworkSetup(
                    command: "-setsocksfirewallproxystate",
                    arguments: [interface, "off"],
                    mode: mode
                )
            }

            // PAC URL
            if proxy.hasPAC {
                try await runNetworkSetup(
                    command: "-setautoproxyurl",
                    arguments: [interface, proxy.pacURL],
                    mode: mode
                )
            }

            // Bypass Domains
            if proxy.hasBypass {
                let domains = proxy.bypassDomains
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                if !domains.isEmpty {
                    try await runNetworkSetup(
                        command: "-setproxybypassdomains",
                        arguments: [interface] + domains,
                        mode: mode
                    )
                }
            }
        } else {
            // Proxy désactivé : couper explicitement tous les types
            try await runNetworkSetup(
                command: "-setwebproxystate",
                arguments: [interface, "off"],
                mode: mode
            )
            try await runNetworkSetup(
                command: "-setsecurewebproxystate",
                arguments: [interface, "off"],
                mode: mode
            )
            try await runNetworkSetup(
                command: "-setsocksfirewallproxystate",
                arguments: [interface, "off"],
                mode: mode
            )
        }
    }

    // MARK: - DHCP Renew

    /// Force un renouvellement du bail DHCP sur l'interface donnée.
    /// Équivalent à `networksetup -setdhcp <service>` — déjà autorisé dans sudoers.
    func renewDHCP(for interface: NetworkInterface) async throws {
        let serviceName = cachedServiceName(forBSD: interface.bsdName, displayName: interface.displayName)
        let mode = await resolveExecutionMode()
        try await runNetworkSetup(command: "-setdhcp", arguments: [serviceName], mode: mode)
        ResoLogger.log(ResoLogger.apply, category: "apply", level: .info, "DHCP renouvelé sur \(serviceName) (\(interface.bsdName))")
    }

    // MARK: - DNS Flush

    func flushDNS() async throws {
        let mode = await resolveExecutionMode()

        switch mode {
        case .sudo:
            try await runSudoFlush()
        case .osascript:
            try await runOsascriptFlush()
        }

        ResoLogger.log(ResoLogger.apply, category: "apply", level: .info, "Cache DNS vidé via \(mode.rawValue)")
    }

    private func runSudoFlush() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            process.arguments = ["-n", "/usr/bin/dscacheutil", "-flushcache"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.terminationHandler = { proc in
                if proc.terminationStatus != 0 {
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Erreur inconnue"
                    continuation.resume(throwing: AppError.networkApplyError(output))
                } else {
                    continuation.resume()
                }
            }
            do { try process.run() } catch { continuation.resume(throwing: AppError.networkApplyError(error.localizedDescription)) }
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            process.arguments = ["-n", "/usr/bin/killall", "-HUP", "mDNSResponder"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.terminationHandler = { proc in
                if proc.terminationStatus != 0 {
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Erreur inconnue"
                    continuation.resume(throwing: AppError.networkApplyError(output))
                } else {
                    continuation.resume()
                }
            }
            do { try process.run() } catch { continuation.resume(throwing: AppError.networkApplyError(error.localizedDescription)) }
        }
    }

    private func runOsascriptFlush() async throws {
        let shellCommand = "/usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder"
        let safeCommand = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(safeCommand)\" with administrator privileges"

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.terminationHandler = { proc in
                if proc.terminationStatus != 0 {
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Erreur inconnue"
                    if output.contains("User canceled") || output.contains("-128") {
                        continuation.resume(throwing: AppError.privilegeRequired)
                    } else {
                        continuation.resume(throwing: AppError.networkApplyError(output))
                    }
                } else {
                    continuation.resume()
                }
            }
            do { try process.run() } catch { continuation.resume(throwing: AppError.networkApplyError(error.localizedDescription)) }
        }
    }

    // MARK: - Execution mode resolution

    /// Détermine le meilleur mode d'exécution disponible.
    /// Priorité : sudo NOPASSWD > osascript.
    private func resolveExecutionMode() async -> ExecutionMode {
        // Tier 1 : sudo NOPASSWD (fichier sudoers.d/reso)
        if SudoersManager.isConfigured {
            if sudoValidated {
                currentMode = .sudo
                return .sudo
            }
            let valid = await SudoersManager.validateSudoAccess()
            if valid {
                sudoValidated = true
                currentMode = .sudo
                return .sudo
            }
            ResoLogger.log(ResoLogger.apply, category: "apply", level: .warning, "Fichier sudoers présent mais validation échouée — fallback osascript")
        }

        // Tier 2 : osascript (prompt admin à chaque fois)
        currentMode = .osascript
        return .osascript
    }

    /// Invalide le cache sudo (appelé après installation/suppression du sudoers).
    func invalidateSudoCache() {
        sudoValidated = false
    }

    /// Invalide le cache des noms de service réseau (à appeler après un refresh réseau).
    func invalidateServiceNameCache() {
        serviceNameCache.removeAll()
    }

    /// Résout le BSD name vers le nom de service réseau, en utilisant un cache en mémoire.
    private func cachedServiceName(forBSD bsdName: String, displayName: String) -> String {
        if let cached = serviceNameCache[bsdName] { return cached }
        let resolved = Self.resolveNetworkServiceName(forBSD: bsdName) ?? displayName
        serviceNameCache[bsdName] = resolved
        return resolved
    }

    // MARK: - validateArgument (conservé pour compatibilité avec les tests existants)

    /// Caractères interdits dans les arguments de commande (injection shell).
    static let forbiddenChars: Set<Character> = [";", "|", "&", "`", "$", "(", ")", "{", "}", "<", ">", "\n", "\r"]

    /// Valide un argument individuel contre l'injection shell.
    func validateArgument(_ arg: String) throws {
        if arg.contains(where: { Self.forbiddenChars.contains($0) }) {
            throw AppError.networkApplyError("Caractère interdit détecté dans l'argument : \(arg)")
        }
    }

    /// Échappe un argument pour utilisation dans un shell via osascript.
    /// Utilise le single-quoting POSIX : tout est littéral sauf les single quotes elles-mêmes.
    func escapeForShell(_ arg: String) -> String {
        let escaped = arg.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }

    // MARK: - runNetworkSetup (délègue à l'executor)

    /// Route l'exécution vers l'executor injectable (production ou mock).
    private func runNetworkSetup(command: String, arguments: [String], mode: ExecutionMode) async throws {
        let cmdLine = "networksetup \(command) \(arguments.joined(separator: " "))"
        ResoLogger.log(ResoLogger.apply, category: "apply", level: .debug, "[\(mode.rawValue)] \(cmdLine)")

        try await executor.run(command: command, arguments: arguments, mode: mode)
    }
}

// MARK: - BSD → Network Service Name resolution

extension NetworkApplier {
    /// Résout le BSD name (ex: "en0") vers le nom de service réseau (ex: "Wi-Fi")
    /// tel qu'attendu par `networksetup`. Utilise SCNetworkService + SCNetworkInterface.
    nonisolated static func resolveNetworkServiceName(forBSD bsdName: String) -> String? {
        guard let prefs = SCPreferencesCreate(nil, "Reso" as CFString, nil) else { return nil }
        guard let services = SCNetworkServiceCopyAll(prefs) as? [SCNetworkService] else { return nil }

        for service in services {
            guard SCNetworkServiceGetEnabled(service),
                  let interface = SCNetworkServiceGetInterface(service),
                  let ifBSD = SCNetworkInterfaceGetBSDName(interface) as? String,
                  ifBSD == bsdName,
                  let name = SCNetworkServiceGetName(service) as? String
            else { continue }
            return name
        }

        return nil
    }
}

// MARK: - DNS Flush standalone

extension NetworkApplier {
    /// Flush DNS direct — nécessite que le process ait les droits.
    nonisolated static func flushDNSSync() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/dscacheutil")
        task.arguments = ["-flushcache"]
        try? task.run()
        task.waitUntilExit()

        let task2 = Process()
        task2.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        task2.arguments = ["-HUP", "mDNSResponder"]
        try? task2.run()
        task2.waitUntilExit()
    }
}
