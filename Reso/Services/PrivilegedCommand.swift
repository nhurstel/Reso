import Foundation

// MARK: - PrivilegedCommand
// Partagé entre l'app et le service système (ResoService).

/// Commande d'administration : binaire et arguments, jamais une chaîne shell.
struct PrivilegedCommand: Equatable, Codable, Sendable {
    let executable: String
    let arguments: [String]
    /// Vrai si la commande échoue toujours sans root, même pour un administrateur.
    var needsRoot = false

    private static let networksetupPath = "/usr/sbin/networksetup"

    static func networksetup(_ subcommand: String, _ arguments: [String]) -> PrivilegedCommand {
        PrivilegedCommand(executable: networksetupPath, arguments: [subcommand] + arguments)
    }

    static let flushDNS = [
        PrivilegedCommand(executable: "/usr/bin/dscacheutil", arguments: ["-flushcache"]),
        PrivilegedCommand(executable: "/usr/bin/killall", arguments: ["-HUP", "mDNSResponder"], needsRoot: true),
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

    // MARK: - Liste du service

    private static let serviceSubcommands: Set<String> = [
        "-setdhcp", "-setmanual", "-setdnsservers", "-setsearchdomains",
        "-setv6automatic", "-setv6off", "-setv6manual",
        "-setwebproxy", "-setsecurewebproxy", "-setsocksfirewallproxy", "-setautoproxyurl", "-setproxybypassdomains",
        "-setwebproxystate", "-setsecurewebproxystate", "-setsocksfirewallproxystate", "-setautoproxystate",
    ]

    /// Le service root n'exécute que ces commandes, quoi que l'app lui demande.
    var isAllowedInService: Bool {
        let hasControl = arguments.contains { $0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }
        guard !hasControl else { return false }
        if executable == Self.networksetupPath { return Self.serviceSubcommands.contains(subcommand) }
        return Self.flushDNS.contains { $0.executable == executable && $0.arguments == arguments }
    }
}
