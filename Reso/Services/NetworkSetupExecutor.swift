import Foundation

// MARK: - NetworkSetupExecutor

/// Exécution injectable d'un lot de commandes privilégiées.
protocol NetworkSetupExecutor: Sendable {
    /// Exécute les commandes dans l'ordre et s'arrête à la première erreur.
    /// En cas d'échec, `rollback` est exécuté, puis l'erreur d'origine est propagée.
    func execute(_ commands: [PrivilegedCommand], rollback: [PrivilegedCommand]) async throws
}

// MARK: - RealNetworkSetupExecutor
// macOS laisse un administrateur changer les réglages réseau sans mot de passe, sauf si
// l'option « Exiger un mot de passe d’administrateur… » est activée. `networksetup` en juge
// lui-même : le lot est essayé tel quel. S'il refuse, le service prend le relais quand
// l'utilisateur l'a installé ; sinon, une invite apparaît.

struct RealNetworkSetupExecutor: NetworkSetupExecutor {

    /// « Command requires admin privileges. » : refus prononcé avant toute modification.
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
        // Un seul script, donc une seule invite, retour arrière compris.
        try await runAsAdministrator(Self.script(commands, rollback: rollback))
    }

    /// Demande à macOS, sans rien changer : le service nommé n'existe pas.
    static func isPasswordRequired() async -> Bool {
        let probe = PrivilegedCommand.networksetup("-setdnsservers", ["Reso-Service-Inexistant", "192.0.2.1"])
        return (try? await runDirectly(probe))?.status == refusedStatus
    }

    private typealias Runner = @Sendable (PrivilegedCommand) async throws -> ProcessOutput

    private static let runDirectly: Runner = { try await ProcessRunner.run($0.executable, $0.arguments) }

    /// - Throws: `Refused` si macOS exige un mot de passe ; aucun réglage n'a alors changé.
    private func runEach(
        _ commands: [PrivilegedCommand], rollback: [PrivilegedCommand], with runner: Runner
    ) async throws {
        for (index, command) in commands.enumerated() {
            do {
                try await run(command, with: runner)
            } catch is Refused where index == 0 {
                throw Refused()
            } catch {
                for command in rollback { await undo(command, with: runner) }
                throw error is Refused ? AppError.privilegeRequired : error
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

    private func undo(_ command: PrivilegedCommand, with runner: Runner) async {
        do {
            try await run(command, with: runner)
        } catch {
            ResoLogger.apply.error("Retour arrière incomplet (\(command.subcommand)) : \(error.localizedDescription)")
        }
    }

    /// `do shell script` ne remonte que stderr, alors que `networksetup` écrit ses erreurs
    /// sur stdout : la sortie est redirigée, et celle du retour arrière ignorée.
    static func script(_ commands: [PrivilegedCommand], rollback: [PrivilegedCommand]) -> String {
        func line(_ command: PrivilegedCommand) -> String {
            ([command.executable] + command.arguments).map(ShellQuoting.posix).joined(separator: " ")
        }
        let apply = commands.map(line).joined(separator: " && ")
        let undo = rollback.map { "\(line($0)) >/dev/null 2>&1; " }.joined()
        return "{ \(apply); } 1>&2 || { \(undo)exit 1; }"
    }
}
