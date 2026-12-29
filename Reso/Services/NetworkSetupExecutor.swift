import Foundation

// MARK: - NetworkSetupExecutor

/// Exécution injectable d'un lot de commandes privilégiées.
protocol NetworkSetupExecutor: Sendable {
    /// Exécute les commandes dans l'ordre et s'arrête à la première erreur.
    /// En cas d'échec, `rollback` est exécuté, puis l'erreur d'origine est propagée.
    func execute(_ commands: [PrivilegedCommand], rollback: [PrivilegedCommand], mode: ExecutionMode) async throws
}

// MARK: - RealNetworkSetupExecutor

struct RealNetworkSetupExecutor: NetworkSetupExecutor {

    /// Préfixe d'exécution en mode accès rapide.
    var sudo = ["/usr/bin/sudo", "-n"]

    func execute(_ commands: [PrivilegedCommand], rollback: [PrivilegedCommand], mode: ExecutionMode) async throws {
        try (commands + rollback).flatMap(\.arguments).forEach(ShellQuoting.validate)

        switch mode {
        case .sudo:
            do {
                for command in commands { try await run(command) }
            } catch {
                for command in rollback { await undo(command) }
                throw error
            }
        case .osascript:
            // Un seul script, donc une seule invite, retour arrière compris.
            try await PrivilegedShell.run(Self.script(commands, rollback: rollback))
        }
    }

    private func run(_ command: PrivilegedCommand) async throws {
        let words = sudo + [command.executable] + command.arguments
        let output: ProcessOutput
        do {
            output = try await ProcessRunner.run(words[0], Array(words.dropFirst()))
        } catch {
            throw AppError.networkApplyError(error.localizedDescription)
        }
        guard output.succeeded else { throw AppError.networkApplyError(output.message) }
    }

    private func undo(_ command: PrivilegedCommand) async {
        do {
            try await run(command)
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
