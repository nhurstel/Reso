import Foundation

// MARK: - LegacySudoersRule
// Until Beta 1.5, Reso could install a sudoers rule to avoid the password.
// It is no longer used and applied to every app of the account: it remains to be removed.

/// Injectable client: tests never touch /etc/sudoers.d.
struct LegacySudoersRule: Sendable {
    var isInstalled: @Sendable () -> Bool
    var remove: @Sendable () async throws -> Void

    static let path = "/etc/sudoers.d/reso"

    static let live = LegacySudoersRule(
        isInstalled: { FileManager.default.fileExists(atPath: path) },
        remove: {
            do {
                try await PrivilegedShell.run("/bin/rm -f \(ShellQuoting.posix(path))")
            } catch AppError.networkApplyError(let message) {
                throw AppError.sudoersError(message)
            }
        }
    )

    /// No rule (previews and tests).
    static let absent = LegacySudoersRule(isInstalled: { false }, remove: {})
}
