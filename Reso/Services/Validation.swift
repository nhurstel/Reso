import Foundation

// MARK: - IPValidator

enum IPValidator {

    static func isValidIPv4(_ string: String) -> Bool {
        var address = in_addr()
        return inet_pton(AF_INET, string, &address) == 1
    }

    static func isValidIPv6(_ string: String) -> Bool {
        var address = in6_addr()
        return inet_pton(AF_INET6, string, &address) == 1
    }

    static func isValidIP(_ string: String) -> Bool {
        isValidIPv4(string) || isValidIPv6(string)
    }

    /// Un masque est une suite de 1 puis de 0 : 255.0.255.0 est une adresse, pas un masque.
    static func isValidSubnetMask(_ string: String) -> Bool {
        guard isValidIPv4(string), let mask = numericIPv4(string), mask != 0 else { return false }
        return (~mask & (~mask &+ 1)) == 0
    }

    static func isValidPort(_ string: String) -> Bool {
        Int(string).map { (1...65535).contains($0) } ?? false
    }

    static func isValidPrefixLength(_ string: String) -> Bool {
        Int(string).map { (1...128).contains($0) } ?? false
    }

    static func prefixLength(from mask: String) -> Int {
        numericIPv4(mask)?.nonzeroBitCount ?? 0
    }

    static func isInSameSubnet(_ ip1: String, _ ip2: String, mask: String) -> Bool {
        guard let a = numericIPv4(ip1), let b = numericIPv4(ip2), let m = numericIPv4(mask) else { return false }
        return (a & m) == (b & m)
    }

    private static func numericIPv4(_ string: String) -> UInt32? {
        let parts = string.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return nil }
        return parts.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

// MARK: - ProfileValidator
// Source unique de validation, partagée par le formulaire, l'import et l'application.

enum ProfileValidator {

    /// - Throws: `AppError.invalidProfile` décrivant le premier champ invalide.
    static func validate(_ profile: NetworkProfile) throws {
        if let problem = problems(in: profile).first {
            throw AppError.invalidProfile(problem)
        }
    }

    /// Tous les problèmes empêchant d'appliquer ce profil.
    static func problems(in profile: NetworkProfile) -> [String] {
        var problems: [String] = []

        if profile.ipMode == .staticIP {
            if profile.ipAddress.isEmpty {
                problems.append("Adresse IP requise en mode manuel")
            } else if !IPValidator.isValidIPv4(profile.ipAddress) {
                problems.append("Adresse IP invalide : \(profile.ipAddress)")
            }
            if !IPValidator.isValidSubnetMask(profile.subnetMask) {
                problems.append("Masque de sous-réseau invalide : \(profile.subnetMask)")
            }
            if !profile.gateway.isEmpty, !IPValidator.isValidIPv4(profile.gateway) {
                problems.append("Passerelle invalide : \(profile.gateway)")
            }
        }

        for server in profile.dnsServers where !IPValidator.isValidIP(server) {
            problems.append("Serveur DNS invalide : \(server)")
        }
        for domain in profile.searchDomains where !isValidDomain(domain) {
            problems.append("Domaine de recherche invalide : \(domain)")
        }

        if profile.ipv6Mode == .manual {
            if !IPValidator.isValidIPv6(profile.ipv6Address) {
                problems.append("Adresse IPv6 invalide : \(profile.ipv6Address)")
            }
            if !IPValidator.isValidPrefixLength(profile.ipv6PrefixLength) {
                problems.append("Longueur de préfixe IPv6 invalide : \(profile.ipv6PrefixLength)")
            }
        }

        return problems + self.problems(in: profile.proxy)
    }

    /// Un proxy désactivé n'est jamais envoyé au système : ses champs ne bloquent rien.
    static func problems(in proxy: ProxyConfig) -> [String] {
        guard proxy.isEnabled else { return [] }
        var problems: [String] = []

        func check(_ label: String, _ host: String, _ port: String) {
            if !isValidHost(host) { problems.append("Hôte du proxy \(label) invalide : \(host)") }
            if !IPValidator.isValidPort(port.trimmingCharacters(in: .whitespaces)) {
                problems.append("Port du proxy \(label) requis, de 1 à 65535")
            }
        }
        if proxy.hasHTTP { check("HTTP", proxy.httpHost, proxy.httpPort) }
        if proxy.hasHTTPS, !proxy.httpsReusesHTTP { check("HTTPS", proxy.httpsHost, proxy.httpsPort) }
        if proxy.hasSOCKS { check("SOCKS", proxy.socksHost, proxy.socksPort) }

        if proxy.hasPAC, !isValidPACURL(proxy.pacURL) {
            problems.append("URL PAC invalide. Format requis : adresse http ou https, sans espace, accent ni guillemet.")
        }
        for domain in proxy.bypassList where !isValidBypassDomain(domain) {
            problems.append("Domaine de contournement invalide : \(domain)")
        }
        return problems
    }

    // MARK: - Règles élémentaires

    /// Label DNS : lettres, chiffres, tirets internes, 63 caractères au plus.
    private static let label = "[a-zA-Z0-9]([a-zA-Z0-9\\-]{0,61}[a-zA-Z0-9])?"
    private static let domain = "\(label)(\\.\(label))*"

    static func isValidDomain(_ value: String) -> Bool {
        matches(value, domain)
    }

    static func isValidHost(_ value: String) -> Bool {
        let host = value.trimmingCharacters(in: .whitespaces)
        return isValidDomain(host) || IPValidator.isValidIPv6(host)
    }

    /// Domaine simple, CIDR, ou joker de premier niveau (`*.example.com`).
    static func isValidBypassDomain(_ value: String) -> Bool {
        matches(value, "\\*\\.\(domain)|\(domain)/[0-9]{1,3}|\(domain)") || IPValidator.isValidIPv6(value)
    }

    /// Depuis macOS 14, `URL(string:)` accepte presque tout en l'encodant, alors que c'est
    /// le texte d'origine qui est transmis au système : ses caractères sont donc vérifiés aussi.
    static func isValidPACURL(_ value: String) -> Bool {
        let text = value.trimmingCharacters(in: .whitespaces)
        let isPlain = text.unicodeScalars.allSatisfy { ("!"..."~").contains($0) && !"'\"\\`".unicodeScalars.contains($0) }
        guard isPlain, let url = URL(string: text),
              let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && url.host != nil
    }

    private static func matches(_ value: String, _ pattern: String) -> Bool {
        value.range(of: "\\A(\(pattern))\\z", options: .regularExpression) != nil
    }
}
