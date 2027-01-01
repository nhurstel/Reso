import Foundation

// MARK: - PrivilegedCommand
// Shared between the app and the system service (ResoService).

/// Administration command: binary and arguments, never a shell string.
struct PrivilegedCommand: Equatable, Codable, Sendable {
    let executable: String
    let arguments: [String]
    /// True if the command always fails without root, even for an administrator.
    var needsRoot = false

    private static let networksetupPath = "/usr/sbin/networksetup"

    static func networksetup(_ subcommand: String, _ arguments: [String]) -> PrivilegedCommand {
        PrivilegedCommand(executable: networksetupPath, arguments: [subcommand] + arguments)
    }

    static let flushDNS = [
        PrivilegedCommand(executable: "/usr/bin/dscacheutil", arguments: ["-flushcache"]),
        PrivilegedCommand(executable: "/usr/bin/killall", arguments: ["-HUP", "mDNSResponder"], needsRoot: true),
    ]

    /// Subcommand, e.g. "-setdhcp".
    var subcommand: String { arguments.first ?? "" }

    /// Logs end up in bug reports: a URL loses its credentials and parameters there.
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

    // MARK: - Commands allowed in the service

    private static let serviceSubcommands: Set<String> = [
        "-setdhcp", "-setmanual", "-setdnsservers", "-setsearchdomains",
        "-setv6automatic", "-setv6off", "-setv6manual",
        "-setwebproxy", "-setsecurewebproxy", "-setsocksfirewallproxy", "-setautoproxyurl", "-setproxybypassdomains",
        "-setwebproxystate", "-setsecurewebproxystate", "-setsocksfirewallproxystate", "-setautoproxystate",
    ]

    /// The root service only runs these commands, whatever the app asks.
    var isAllowedInService: Bool {
        let hasControl = arguments.contains { $0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }
        guard !hasControl else { return false }
        if executable == Self.networksetupPath { return Self.serviceSubcommands.contains(subcommand) }
        return Self.flushDNS.contains { $0.executable == executable && $0.arguments == arguments }
    }
}
