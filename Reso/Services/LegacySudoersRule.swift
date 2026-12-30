import Foundation

// MARK: - LegacySudoersRule
// Jusqu'à la Beta 1.5, Reso pouvait installer une règle sudoers pour éviter le mot de passe.
// Elle ne sert plus et valait pour toutes les apps du compte : il reste à la supprimer.

/// Client injectable : les tests ne touchent jamais /etc/sudoers.d.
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

    /// Aucune règle (aperçus et tests).
    static let absent = LegacySudoersRule(isInstalled: { false }, remove: {})
}
