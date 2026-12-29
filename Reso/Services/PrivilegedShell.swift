import Foundation

// MARK: - ShellQuoting

/// `.literal` est indispensable : sans elle, Swift ignore un délimiteur suivi d'un accent
/// combinant (`'` + U+0301), alors que le shell et AppleScript l'interprètent toujours.
enum ShellQuoting {

    /// Échappe un argument avec le single-quoting POSIX : tout est littéral,
    /// y compris `$`, `&`, `;` et les parenthèses (« USB LAN (2) » est un nom de service valide).
    static func posix(_ argument: String) -> String {
        "'" + argument.replacingOccurrences(of: "'", with: "'\\''", options: .literal) + "'"
    }

    /// Échappe un texte pour l'insérer dans une chaîne AppleScript.
    static func appleScript(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\", options: .literal)
            .replacingOccurrences(of: "\"", with: "\\\"", options: .literal)
    }

    /// Refuse les caractères de contrôle, seuls caractères sans usage légitime ici.
    static func validate(_ argument: String) throws {
        let hasControl = argument.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        guard !hasControl else {
            throw AppError.networkApplyError("caractère de contrôle interdit dans un argument")
        }
    }
}

// MARK: - PrivilegedShell
// Exécute une commande shell en root après une invite administrateur unique.

enum PrivilegedShell {

    /// L'utilisateur peut mettre du temps à saisir son mot de passe.
    private static let timeout: TimeInterval = 300

    static func run(_ command: String) async throws {
        let script = "do shell script \"\(ShellQuoting.appleScript(command))\" with administrator privileges"
        let output = try await ProcessRunner.run("/usr/bin/osascript", ["-e", script], timeout: timeout)
        guard !output.succeeded else { return }
        if output.message.contains("(-128)") { throw AppError.privilegeRequired }
        throw AppError.networkApplyError(cleanedMessage(output.message))
    }

    /// « 0:52: execution error: message (4) » → « message »
    static func cleanedMessage(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"^\d+:\d+: execution error: "#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #" \(-?\d+\)$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
