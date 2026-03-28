import Foundation

// MARK: - NetworkSetupExecutor

/// Protocole injectable pour l'exécution des commandes networksetup.
/// Permet de remplacer l'exécution système réelle par un mock dans les tests.
protocol NetworkSetupExecutor: Sendable {
    /// Exécute une commande networksetup avec les arguments donnés selon le mode d'exécution.
    /// - Parameters:
    ///   - command: La commande networksetup (ex: "-setdhcp", "-setmanual").
    ///   - arguments: Les arguments positionnels (service name, adresses, etc.).
    ///   - mode: Le mode d'exécution (sudo NOPASSWD ou osascript).
    /// - Throws: `AppError.networkApplyError` ou `AppError.privilegeRequired` en cas d'échec.
    func run(command: String, arguments: [String], mode: ExecutionMode) async throws
}

// MARK: - RealNetworkSetupExecutor

/// Implémentation de production : route vers sudo ou osascript selon le mode.
final class RealNetworkSetupExecutor: NetworkSetupExecutor {

    func run(command: String, arguments: [String], mode: ExecutionMode) async throws {
        switch mode {
        case .sudo:
            try await executeViaSudo(command: command, arguments: arguments)
        case .osascript:
            try await executeViaOsascript(command: command, arguments: arguments)
        }
    }

    // MARK: - sudo execution

    private func executeViaSudo(command: String, arguments: [String]) async throws {
        try await runSudo(
            executable: "/usr/sbin/networksetup",
            arguments: [command] + arguments
        )
    }

    /// Exécute un binaire via `sudo -n` (NOPASSWD, sans prompt).
    private func runSudo(executable: String, arguments: [String]) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
                    process.arguments = ["-n", executable] + arguments

                    let pipe = Pipe()
                    process.standardOutput = pipe
                    process.standardError = pipe

                    process.terminationHandler = { terminatedProcess in
                        if terminatedProcess.terminationStatus != 0 {
                            let data = pipe.fileHandleForReading.readDataToEndOfFile()
                            let output = String(data: data, encoding: .utf8)?
                                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Erreur inconnue"
                            continuation.resume(throwing: AppError.networkApplyError(output))
                        } else {
                            continuation.resume()
                        }
                    }

                    do {
                        try process.run()
                    } catch {
                        continuation.resume(throwing: AppError.networkApplyError(error.localizedDescription))
                    }
                }
            }

            // Watchdog : timeout après 30 secondes
            group.addTask {
                try await Task.sleep(for: .seconds(30))
                throw AppError.networkApplyError("Timeout : la commande n'a pas répondu en 30 secondes")
            }

            // Le premier à finir gagne, l'autre est annulé
            try await group.next()
            group.cancelAll()
        }
    }

    // MARK: - osascript execution

    /// Caractères interdits dans les arguments de commande (injection shell).
    static let forbiddenChars: Set<Character> = [";", "|", "&", "`", "$", "(", ")", "{", "}", "<", ">", "\n", "\r"]

    private func validateArgument(_ arg: String) throws {
        if arg.contains(where: { Self.forbiddenChars.contains($0) }) {
            throw AppError.networkApplyError("Caractère interdit détecté dans l'argument : \(arg)")
        }
    }

    private func executeViaOsascript(command: String, arguments: [String]) async throws {
        try validateArgument(command)
        for arg in arguments {
            try validateArgument(arg)
        }

        let allArgs = [command] + arguments
        let escapedArgs = allArgs.map { escapeForShell($0) }
        let shellCommand = "/usr/sbin/networksetup " + escapedArgs.joined(separator: " ")

        try await runOsascript(shellCommand: shellCommand)
    }

    /// Exécute un script shell via osascript avec privilèges admin.
    private func runOsascript(shellCommand: String) async throws {
        let safeCommand = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(safeCommand)\" with administrator privileges"

        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            process.terminationHandler = { terminatedProcess in
                if terminatedProcess.terminationStatus != 0 {
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Erreur inconnue"

                    if output.contains("User canceled") || output.contains("-128") {
                        continuation.resume(throwing: AppError.privilegeRequired)
                    } else {
                        continuation.resume(throwing: AppError.networkApplyError(output))
                    }
                } else {
                    continuation.resume()
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: AppError.networkApplyError(error.localizedDescription))
            }
        }
    }

    private func escapeForShell(_ arg: String) -> String {
        let escaped = arg.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }
}
