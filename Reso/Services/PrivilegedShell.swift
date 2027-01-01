import Foundation

// MARK: - ShellQuoting

/// `.literal` is essential: without it, Swift ignores a delimiter followed by a combining
/// accent (`'` + U+0301), whereas the shell and AppleScript always interpret it.
enum ShellQuoting {

    /// Escapes an argument with POSIX single-quoting: everything is literal,
    /// including `$`, `&`, `;` and parentheses ("USB LAN (2)" is a valid service name).
    static func posix(_ argument: String) -> String {
        "'" + argument.replacingOccurrences(of: "'", with: "'\\''", options: .literal) + "'"
    }

    /// Escapes a text to insert it into an AppleScript string.
    static func appleScript(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\", options: .literal)
            .replacingOccurrences(of: "\"", with: "\\\"", options: .literal)
    }

    /// Refuses control characters, the only ones without a legitimate use here.
    static func validate(_ argument: String) throws {
        let hasControl = argument.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        guard !hasControl else {
            throw AppError.networkApplyError(String(localized: "control character not allowed in an argument"))
        }
    }
}

// MARK: - PrivilegedShell
// Runs a shell command as root after a single administrator prompt.

enum PrivilegedShell {

    /// The user may take some time to enter the password.
    private static let timeout: TimeInterval = 300
    /// Returned by the script when part of the previous settings could not be restored.
    static let incompleteRollbackStatus: Int32 = 75

    static func run(_ command: String) async throws {
        let script = "do shell script \"\(ShellQuoting.appleScript(command))\" with administrator privileges"
        let output = try await ProcessRunner.run("/usr/bin/osascript", ["-e", script], timeout: timeout)
        guard !output.succeeded else { return }
        throw error(from: output.message)
    }

    static func error(from message: String) -> AppError {
        if message.contains("(-128)") { return .privilegeRequired }
        let cause = AppError.networkApplyError(cleanedMessage(message))
        // `do shell script` puts the exit code of the script at the end of its message.
        return message.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("(\(incompleteRollbackStatus))")
            ? .incompleteRollback(cause: cause.localizedDescription) : cause
    }

    /// "0:52: execution error: message (4)" → "message"
    static func cleanedMessage(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"^\d+:\d+: execution error: "#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #" \(-?\d+\)$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
