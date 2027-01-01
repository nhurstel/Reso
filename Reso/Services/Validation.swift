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

    /// The single spelling of an IPv6 address; any other text is returned as is.
    static func canonical(_ string: String) -> String {
        var address = in6_addr()
        guard inet_pton(AF_INET6, string, &address) == 1 else { return string }
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        return inet_ntop(AF_INET6, &address, &buffer, socklen_t(buffer.count)) == nil ? string : String(cString: buffer)
    }

    static func isValidIP(_ string: String) -> Bool {
        isValidIPv4(string) || isValidIPv6(string)
    }

    /// A mask is a run of 1s followed by 0s: 255.0.255.0 is an address, not a mask.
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
// Single source of validation, shared by the form, the import and the application.

enum ProfileValidator {

    /// - Throws: `AppError.invalidProfile` describing the first invalid field.
    static func validate(_ profile: NetworkProfile) throws {
        if let problem = problems(in: profile).first {
            throw AppError.invalidProfile(problem)
        }
    }

    /// All the problems that prevent applying this profile.
    static func problems(in profile: NetworkProfile) -> [String] {
        var problems: [String] = []

        if profile.ipMode == .staticIP {
            if profile.ipAddress.isEmpty {
                problems.append(String(localized: "IP address required in manual mode"))
            } else if !IPValidator.isValidIPv4(profile.ipAddress) {
                problems.append(String(localized: "Invalid IP address: \(profile.ipAddress)"))
            }
            if !IPValidator.isValidSubnetMask(profile.subnetMask) {
                problems.append(String(localized: "Invalid subnet mask: \(profile.subnetMask)"))
            }
            if !profile.gateway.isEmpty, !IPValidator.isValidIPv4(profile.gateway) {
                problems.append(String(localized: "Invalid gateway: \(profile.gateway)"))
            }
        }

        for server in profile.dnsServers where !IPValidator.isValidIP(server) {
            problems.append(String(localized: "Invalid DNS server: \(server)"))
        }
        for domain in profile.searchDomains where !isValidDomain(domain) {
            problems.append(String(localized: "Invalid search domain: \(domain)"))
        }

        if profile.ipv6Mode == .manual {
            if !IPValidator.isValidIPv6(profile.ipv6Address) {
                problems.append(String(localized: "Invalid IPv6 address: \(profile.ipv6Address)"))
            }
            if !IPValidator.isValidPrefixLength(profile.ipv6PrefixLength) {
                problems.append(String(localized: "Invalid IPv6 prefix length: \(profile.ipv6PrefixLength)"))
            }
            if !profile.ipv6Gateway.isEmpty, !IPValidator.isValidIPv6(profile.ipv6Gateway) {
                problems.append(String(localized: "Invalid IPv6 gateway: \(profile.ipv6Gateway)"))
            }
        }

        return problems + self.problems(in: profile.proxy)
    }

    /// A disabled proxy is never sent to the system: its fields block nothing.
    static func problems(in proxy: ProxyConfig) -> [String] {
        guard proxy.isEnabled else { return [] }
        var problems: [String] = []

        func check(_ label: String, _ host: String, _ port: String) {
            if !isValidHost(host) { problems.append(String(localized: "Invalid \(label) proxy host: \(host)")) }
            if !IPValidator.isValidPort(port.trimmingCharacters(in: .whitespaces)) {
                problems.append(String(localized: "\(label) proxy port required, from 1 to 65535"))
            }
        }
        if proxy.hasHTTP { check("HTTP", proxy.httpHost, proxy.httpPort) }
        if proxy.hasHTTPS, !proxy.httpsReusesHTTP { check("HTTPS", proxy.httpsHost, proxy.httpsPort) }
        if proxy.hasSOCKS { check("SOCKS", proxy.socksHost, proxy.socksPort) }

        if proxy.hasPAC, !isValidPACURL(proxy.pacURL) {
            problems.append(String(localized: "Invalid PAC URL. Required format: http or https address, without spaces, accents or quotation marks."))
        }
        for domain in proxy.bypassList where !isValidBypassDomain(domain) {
            problems.append(String(localized: "Invalid bypass domain: \(domain)"))
        }
        return problems
    }

    // MARK: - Basic rules

    /// DNS label: letters, digits, inner hyphens, 63 characters at most.
    private static let label = "[a-zA-Z0-9]([a-zA-Z0-9\\-]{0,61}[a-zA-Z0-9])?"
    private static let domain = "\(label)(\\.\(label))*"

    static func isValidDomain(_ value: String) -> Bool {
        matches(value, domain)
    }

    static func isValidHost(_ value: String) -> Bool {
        let host = value.trimmingCharacters(in: .whitespaces)
        return isValidDomain(host) || IPValidator.isValidIPv6(host)
    }

    /// Plain domain, CIDR, first-level wildcard (`*.example.com`), or start of an IPv4 address (`192.168.*`).
    static func isValidBypassDomain(_ value: String) -> Bool {
        matches(value, "\\*\\.\(domain)|([0-9]{1,3}\\.){1,3}\\*|\(domain)/[0-9]{1,3}|\(domain)") || IPValidator.isValidIPv6(value)
    }

    /// Since macOS 14, `URL(string:)` accepts almost anything by encoding it, whereas the original
    /// text is what reaches the system: its characters are therefore checked too.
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
