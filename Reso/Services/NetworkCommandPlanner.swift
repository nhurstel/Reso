import Foundation

// MARK: - NetworkCommandPlanner
// Turns a profile into commands, without side effects. The whole profile is validated
// before the first command is produced: an entry error can no longer
// leave an interface half configured.

enum NetworkCommandPlanner {

    // MARK: - Applying a profile

    /// - Throws: `AppError.invalidProfile` if a field is invalid.
    static func commands(for profile: NetworkProfile, service: String) throws -> [PrivilegedCommand] {
        try ProfileValidator.validate(profile)
        var plan: [PrivilegedCommand] = []

        switch profile.ipMode {
        case .dhcp:
            plan.append(.networksetup("-setdhcp", [service]))
        case .staticIP:
            let gateway = profile.gateway.isEmpty ? [] : [profile.gateway]
            plan.append(.networksetup("-setmanual", [service, profile.ipAddress, profile.subnetMask] + gateway))
        }

        // "empty" clears the values left by the previous profile
        plan.append(.networksetup("-setdnsservers", [service] + list(profile.dnsServers, ifEmpty: "empty")))
        plan.append(.networksetup("-setsearchdomains", [service] + list(profile.searchDomains, ifEmpty: "empty")))

        switch profile.ipv6Mode {
        case .automatic: plan.append(.networksetup("-setv6automatic", [service]))
        case .disabled:  plan.append(.networksetup("-setv6off", [service]))
        case .manual:
            let gateway = profile.ipv6Gateway.isEmpty ? [] : [profile.ipv6Gateway]
            plan.append(.networksetup(
                "-setv6manual", [service, profile.ipv6Address, profile.ipv6PrefixLength] + gateway))
        }

        return plan + commands(for: profile.proxy, service: service)
    }

    private static func commands(for proxy: ProxyConfig, service: String) -> [PrivilegedCommand] {
        let isOn = proxy.isEnabled
        var plan = [
            isOn && proxy.hasHTTP
                ? ProxyKind.web.set(service, proxy.httpHost, proxy.httpPort) : ProxyKind.web.state(service, on: false),
            isOn && proxy.hasHTTPS
                ? ProxyKind.secureWeb.set(service, proxy.effectiveHTTPSHost, proxy.effectiveHTTPSPort)
                : ProxyKind.secureWeb.state(service, on: false),
            isOn && proxy.hasSOCKS
                ? ProxyKind.socks.set(service, proxy.socksHost, proxy.socksPort) : ProxyKind.socks.state(service, on: false),
            // The PAC is independent of manual proxies: without this reset,
            // the one from the previous profile keeps routing the traffic.
            isOn && proxy.hasPAC
                ? .networksetup("-setautoproxyurl", [service, proxy.pacURL.trimmingCharacters(in: .whitespaces)])
                : .networksetup("-setautoproxystate", [service, "off"]),
        ]
        // Without a proxy, the bypass list has no effect: the system one is kept.
        if isOn {
            plan.append(.networksetup("-setproxybypassdomains", [service] + list(proxy.bypassList, ifEmpty: "Empty")))
        }
        return plan
    }

    // MARK: - Changing the address

    /// Replaces address, subnet mask and gateway, and keeps the rest of the interface.
    /// - Parameter dnsInUse: servers in use. When leaving DHCP, those of the lease
    ///   disappear: unless written back, no name would resolve anymore.
    /// - Throws: `AppError.invalidProfile` if a value is invalid.
    static func commands(
        for settings: AddressSettings, dnsInUse: [String], from current: ServiceConfiguration, service: String
    ) throws -> [PrivilegedCommand] {
        if let problem = settings.problems.first { throw AppError.invalidProfile(problem) }
        let values = settings.trimmed
        let gateway = values.gateway.isEmpty ? [] : [values.gateway]
        var plan = [PrivilegedCommand.networksetup("-setmanual", [service, values.address, values.mask] + gateway)]
        if case .manual = current.ipv4 { return plan }
        let servers = dnsInUse.filter(IPValidator.isValidIP)
        if current.dnsServers.isEmpty, !servers.isEmpty {
            plan.append(.networksetup("-setdnsservers", [service] + servers))
        }
        return plan
    }

    // MARK: - Rolling back

    /// Commands that restore the service to the state recorded before `applied`.
    static func commands(
        restoring config: ServiceConfiguration, service: String, undoing applied: [PrivilegedCommand]
    ) -> [PrivilegedCommand] {
        var plan: [PrivilegedCommand] = []
        func touched(_ subcommand: String) -> Bool { applied.contains { $0.subcommand == subcommand } }

        switch config.ipv4 {
        case .dhcp:
            plan.append(.networksetup("-setdhcp", [service]))
        case .manual(let address, let mask, let router):
            plan.append(.networksetup("-setmanual", [service, address, mask] + (router.map { [$0] } ?? [])))
        case .other:
            break // PPP, BootP…: modes Reso cannot reproduce
        }

        plan.append(.networksetup("-setdnsservers", [service] + list(config.dnsServers, ifEmpty: "empty")))
        plan.append(.networksetup("-setsearchdomains", [service] + list(config.searchDomains, ifEmpty: "empty")))

        switch config.ipv6 {
        case .automatic: plan.append(.networksetup("-setv6automatic", [service]))
        case .off:       plan.append(.networksetup("-setv6off", [service]))
        case .manual(let address, let prefix, let router):
            plan.append(.networksetup("-setv6manual", [service, address, "\(prefix)"] + (router.map { [$0] } ?? [])))
        case .other:
            break
        }

        for (kind, endpoint) in [
            (ProxyKind.web, config.webProxy), (.secureWeb, config.secureWebProxy), (.socks, config.socksProxy),
        ] {
            if let endpoint, touched(kind.setCommand) {
                plan.append(kind.set(service, endpoint.host, "\(endpoint.port)"))
            } else {
                // Same host: changing the state is enough and preserves any authentication.
                plan.append(kind.state(service, on: endpoint != nil))
            }
        }
        if let pacURL = config.pacURL, touched("-setautoproxyurl") {
            plan.append(.networksetup("-setautoproxyurl", [service, pacURL]))
        } else {
            plan.append(.networksetup("-setautoproxystate", [service, config.pacURL == nil ? "off" : "on"]))
        }
        if touched("-setproxybypassdomains") {
            plan.append(.networksetup("-setproxybypassdomains", [service] + list(config.bypassDomains, ifEmpty: "Empty")))
        }
        return plan
    }

    // MARK: - Private

    private static func list(_ values: [String], ifEmpty keyword: String) -> [String] {
        values.isEmpty ? [keyword] : values
    }
}

// MARK: - ProxyKind

private enum ProxyKind: String {
    case web = "webproxy"
    case secureWeb = "securewebproxy"
    case socks = "socksfirewallproxy"

    var setCommand: String { "-set\(rawValue)" }

    /// Setting the host is enough to turn the proxy on. The last argument is "authenticated":
    /// "on" would require a user name and a password.
    func set(_ service: String, _ host: String, _ port: String) -> PrivilegedCommand {
        .networksetup(setCommand, [
            service, host.trimmingCharacters(in: .whitespaces), port.trimmingCharacters(in: .whitespaces), "off",
        ])
    }

    func state(_ service: String, on: Bool) -> PrivilegedCommand {
        .networksetup("\(setCommand)state", [service, on ? "on" : "off"])
    }
}
