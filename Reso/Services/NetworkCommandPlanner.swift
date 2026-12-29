import Foundation

// MARK: - PrivilegedCommand

/// Commande à exécuter en root : binaire et arguments, jamais une chaîne shell.
struct PrivilegedCommand: Equatable, Sendable {
    let executable: String
    let arguments: [String]

    static func networksetup(_ subcommand: String, _ arguments: [String]) -> PrivilegedCommand {
        PrivilegedCommand(executable: "/usr/sbin/networksetup", arguments: [subcommand] + arguments)
    }

    static let flushDNS = [
        PrivilegedCommand(executable: "/usr/bin/dscacheutil", arguments: ["-flushcache"]),
        PrivilegedCommand(executable: "/usr/bin/killall", arguments: ["-HUP", "mDNSResponder"]),
    ]

    /// Sous-commande, ex. « -setdhcp ».
    var subcommand: String { arguments.first ?? "" }

    /// Les journaux partent dans les rapports de bug : une URL y perd identifiants et paramètres.
    var logDescription: String {
        arguments.map { argument in
            guard argument.contains("://") else { return argument }
            guard var url = URLComponents(string: argument) else { return "<URL>" }
            url.user = nil
            url.password = nil
            url.query = nil
            url.fragment = nil
            return url.string ?? "<URL>"
        }.joined(separator: " ")
    }
}

// MARK: - NetworkCommandPlanner
// Traduit un profil en commandes, sans effet de bord. Tout le profil est validé
// avant de produire la première commande : une erreur de saisie ne peut plus
// laisser une interface à moitié configurée.

enum NetworkCommandPlanner {

    // MARK: - Appliquer un profil

    /// - Throws: `AppError.invalidProfile` si un champ est invalide.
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

        // « empty » efface les valeurs laissées par le profil précédent
        plan.append(.networksetup("-setdnsservers", [service] + list(profile.dnsServers, ifEmpty: "empty")))
        plan.append(.networksetup("-setsearchdomains", [service] + list(profile.searchDomains, ifEmpty: "empty")))

        switch profile.ipv6Mode {
        case .automatic: plan.append(.networksetup("-setv6automatic", [service]))
        case .disabled:  plan.append(.networksetup("-setv6off", [service]))
        case .manual:
            plan.append(.networksetup("-setv6manual", [service, profile.ipv6Address, profile.ipv6PrefixLength]))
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
            // Le PAC est indépendant des proxys manuels : sans cette remise à zéro,
            // celui du profil précédent continue de router le trafic.
            isOn && proxy.hasPAC
                ? .networksetup("-setautoproxyurl", [service, proxy.pacURL.trimmingCharacters(in: .whitespaces)])
                : .networksetup("-setautoproxystate", [service, "off"]),
        ]
        // Sans proxy, la liste de contournement est sans effet : celle du système est gardée.
        if isOn {
            plan.append(.networksetup("-setproxybypassdomains", [service] + list(proxy.bypassList, ifEmpty: "Empty")))
        }
        return plan
    }

    // MARK: - Changer l'adresse

    /// Remplace adresse, masque et passerelle, et garde le reste de l'interface.
    /// - Parameter dnsInUse: serveurs en cours d'utilisation. En quittant DHCP, ceux du bail
    ///   disparaissent : sans les réécrire, plus aucun nom ne serait résolu.
    /// - Throws: `AppError.invalidProfile` si une valeur est invalide.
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

    // MARK: - Revenir en arrière

    /// Commandes qui remettent le service dans l'état relevé avant `applied`.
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
            break // PPP, BootP… : modes que Reso ne sait pas reproduire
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
                // Hôte inchangé : changer l'état suffit et préserve une éventuelle authentification.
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

    // MARK: - Privé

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

    /// Définir l'hôte suffit à activer le proxy. Le dernier argument est « authentifié » :
    /// « on » exigerait un identifiant et un mot de passe.
    func set(_ service: String, _ host: String, _ port: String) -> PrivilegedCommand {
        .networksetup(setCommand, [
            service, host.trimmingCharacters(in: .whitespaces), port.trimmingCharacters(in: .whitespaces), "off",
        ])
    }

    func state(_ service: String, on: Bool) -> PrivilegedCommand {
        .networksetup("\(setCommand)state", [service, on ? "on" : "off"])
    }
}
