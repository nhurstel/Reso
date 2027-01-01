import Foundation

// MARK: - NetworkSetupExecutor

/// Injectable execution of a batch of privileged commands.
protocol NetworkSetupExecutor: Sendable {
    /// Runs the commands in order and stops at the first error.
    /// On failure, `rollback` is run, then the original error is rethrown.
    func execute(_ commands: [PrivilegedCommand], rollback: [PrivilegedCommand]) async throws
}

// MARK: - RealNetworkSetupExecutor
// macOS lets an administrator change network settings without a password, unless the
// "Require an administrator password…" option is on. `networksetup` decides
// by itself: the batch is tried as is. If it refuses, the service takes over when
// the user has installed it; otherwise, a prompt appears.

struct RealNetworkSetupExecutor: NetworkSetupExecutor {

    /// "Command requires admin privileges.": refused before any change.
    static let refusedStatus: Int32 = 14

    private struct Refused: Error {}

    var service = PrivilegedService.fixed(.notInstalled)
    var runAsAdministrator: @Sendable (_ script: String) async throws -> Void = { try await PrivilegedShell.run($0) }

    func execute(_ commands: [PrivilegedCommand], rollback: [PrivilegedCommand]) async throws {
        try (commands + rollback).flatMap(\.arguments).forEach(ShellQuoting.validate)

        if !commands.contains(where: \.needsRoot) {
            do { return try await runEach(commands, rollback: rollback, with: Self.runDirectly) } catch is Refused {}
        }
        if await service.status() == .active {
            return try await runEach(commands, rollback: rollback, with: service.run)
        }
        // A single script, hence a single prompt, rollback included.
        try await runAsAdministrator(Self.script(commands, rollback: rollback))
    }

    /// Asks macOS without changing anything: the named service does not exist.
    static func isPasswordRequired() async -> Bool {
        let probe = PrivilegedCommand.networksetup("-setdnsservers", ["Reso-Service-Inexistant", "192.0.2.1"])
        return (try? await runDirectly(probe))?.status == refusedStatus
    }

    private typealias Runner = @Sendable (PrivilegedCommand) async throws -> ProcessOutput

    private static let runDirectly: Runner = { try await ProcessRunner.run($0.executable, $0.arguments) }

    /// - Throws: `Refused` if macOS requires a password; no setting has changed in that case.
    private func runEach(
        _ commands: [PrivilegedCommand], rollback: [PrivilegedCommand], with runner: Runner
    ) async throws {
        for (index, command) in commands.enumerated() {
            do {
                try await run(command, with: runner)
            } catch is Refused where index == 0 {
                throw Refused()
            } catch {
                var isRestored = true
                for command in rollback where await !undo(command, with: runner) { isRestored = false }
                let cause = error is Refused ? AppError.privilegeRequired : error
                throw isRestored ? cause : AppError.incompleteRollback(cause: cause.localizedDescription)
            }
        }
    }

    private func run(_ command: PrivilegedCommand, with runner: Runner) async throws {
        let output: ProcessOutput
        do {
            output = try await runner(command)
        } catch {
            throw AppError.networkApplyError(error.localizedDescription)
        }
        if output.status == Self.refusedStatus { throw Refused() }
        guard output.succeeded else { throw AppError.networkApplyError(output.message) }
    }

    /// False if the setting could not be restored.
    private func undo(_ command: PrivilegedCommand, with runner: Runner) async -> Bool {
        do {
            try await run(command, with: runner)
            return true
        } catch {
            ResoLogger.apply.error("Incomplete rollback (\(command.subcommand)): \(error.localizedDescription)")
            return false
        }
    }

    /// `do shell script` only reports stderr, whereas `networksetup` writes its errors
    /// to stdout: the output is redirected. The exit code tells whether the rollback is complete.
    static func script(_ commands: [PrivilegedCommand], rollback: [PrivilegedCommand]) -> String {
        func line(_ command: PrivilegedCommand) -> String {
            ([command.executable] + command.arguments).map(ShellQuoting.posix).joined(separator: " ")
        }
        let apply = commands.map(line).joined(separator: " && ")
        let undo = rollback.map { "\(line($0)) >/dev/null 2>&1 || s=\(PrivilegedShell.incompleteRollbackStatus); " }.joined()
        return "{ \(apply); } 1>&2 || { s=1; \(undo)exit $s; }"
    }
}
