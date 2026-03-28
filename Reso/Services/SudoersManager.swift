import Foundation

// MARK: - SudoersManager
// Gère l'installation du fichier /etc/sudoers.d/reso pour autoriser
// networksetup, dscacheutil et killall sans mot de passe.
// → Un seul prompt admin à l'installation, puis zéro prompt ensuite.

enum SudoersManager {

    static let sudoersFilePath = "/etc/sudoers.d/reso"

    // MARK: - Status

    /// Vérifie si le fichier sudoers Reso existe et contient le marqueur `# Reso`.
    /// Un fichier vide, illisible ou sans marqueur est considéré comme non configuré.
    static var isConfigured: Bool {
        let path = sudoersFilePath
        guard FileManager.default.fileExists(atPath: path),
              let content = try? String(contentsOfFile: path, encoding: .utf8),
              !content.isEmpty else { return false }
        return content.contains("# Reso")
    }

    /// Teste si `sudo -n networksetup` passe sans mot de passe.
    static func validateSudoAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            process.arguments = ["-n", "/usr/sbin/networksetup", "-listallnetworkservices"]
            process.standardOutput = Pipe()
            process.standardError = Pipe()

            process.terminationHandler = { proc in
                continuation.resume(returning: proc.terminationStatus == 0)
            }

            do {
                try process.run()
            } catch {
                continuation.resume(returning: false)
            }
        }
    }

    // MARK: - Install

    /// Installe la règle sudoers via osascript (un seul prompt admin).
    /// Après installation, `sudo networksetup` fonctionne sans mot de passe.
    static func install() async throws {
        let username = NSUserName()
        guard !username.isEmpty else {
            throw AppError.sudoersError("Impossible de déterminer le nom d'utilisateur")
        }

        // SEC-C2: Trailing wildcard (*) on each subcommand — rationale and risk assessment.
        //
        // Each rule pins a specific networksetup subcommand (e.g. -setdhcp, -setmanual) and
        // uses * only to match the arguments that follow (service name, IP, mask, etc.).
        // This is scoped privilege escalation, not open-ended root access.
        //
        // Why not generate fixed rules with exact arguments at install time?
        //   - Network service names (e.g. "Wi-Fi", "Thunderbolt Ethernet", user-renamed adapters)
        //     are discovered at runtime via `networksetup -listallnetworkservices`.
        //   - They are user-specific and may change after installation (new interface, rename).
        //   - Hardcoding them at install time would silently break every subsequent profile
        //     application whenever the user's network topology changes.
        //   - Re-installing sudoers rules on every topology change would require repeated
        //     admin prompts, defeating the purpose of a one-time privilege grant.
        //
        // Residual risk: any process running as the current user could invoke these exact
        // subcommands with arbitrary arguments without a password prompt.
        // Accepted trade-off: this matches the threat model of a non-sandboxed, non-App-Store
        // utility running as the user. The subcommand surface is bounded to the 15 operations
        // Reso actually performs, not the full networksetup command space.
        //
        // Mitigations in place:
        //   - Only 15 specific subcommands are listed (no blanket `networksetup *`).
        //   - The sudoers file is validated by `visudo -c -f` before installation (SEC-C1).
        //   - The temporary file is written with 0600 permissions before the privileged copy.
        //   - Paths are POSIX-single-quoted throughout to prevent shell injection (ARC-C3).

        // Contenu du fichier sudoers
        let content = [
            "# Reso — autoriser networksetup (sous-commandes spécifiques) et DNS flush sans mot de passe",
            // IPv4
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setdhcp *",
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setmanual *",
            // DNS
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setdnsservers *",
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setsearchdomains *",
            // IPv6
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setv6automatic *",
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setv6off *",
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setv6manual *",
            // Proxy HTTP
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setwebproxy *",
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setwebproxystate *",
            // Proxy HTTPS
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setsecurewebproxy *",
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setsecurewebproxystate *",
            // Proxy SOCKS
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setsocksfirewallproxy *",
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setsocksfirewallproxystate *",
            // Proxy PAC / Bypass
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setautoproxyurl *",
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -setproxybypassdomains *",
            // DNS flush
            "\(username) ALL=(root) NOPASSWD: /usr/bin/dscacheutil -flushcache",
            "\(username) ALL=(root) NOPASSWD: /usr/bin/killall -HUP mDNSResponder",
            // Validation — lecture seule, utilisée par validateSudoAccess()
            "\(username) ALL=(root) NOPASSWD: /usr/sbin/networksetup -listallnetworkservices",
            "" // trailing newline requise par sudoers
        ].joined(separator: "\n")

        // Écrire dans un fichier temporaire (pas besoin de privilèges)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("reso-sudoers-\(UUID().uuidString)")
        try content.write(to: tempURL, atomically: true, encoding: .utf8)

        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }

        // Restreindre immédiatement les permissions du fichier temporaire (SEC-C1)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: tempURL.path
        )

        // Valider la syntaxe sudoers avant toute installation (SEC-C1)
        try await validateWithVisudo(fileURL: tempURL)

        // Commande shell unique : mkdir + cp + chmod + chown
        // Un seul prompt admin via osascript
        // Paths single-quotés POSIX pour éviter l'injection (ARC-C3)
        let tempPathEscaped = posixSingleQuote(tempURL.path)
        let destPathEscaped = posixSingleQuote(sudoersFilePath)
        let cmd = [
            "/bin/mkdir -p /etc/sudoers.d",
            "/bin/cp \(tempPathEscaped) \(destPathEscaped)",
            "/bin/chmod 0440 \(destPathEscaped)",
            "/usr/sbin/chown root:wheel \(destPathEscaped)"
        ].joined(separator: " && ")

        try await runPrivilegedShell(cmd)

        // Vérifier que sudo fonctionne effectivement sans mot de passe
        let valid = await validateSudoAccess()
        guard valid else {
            throw AppError.sudoersError(
                "Installation réussie mais sudo -n ne fonctionne pas. Vérifiez /etc/sudoers."
            )
        }

        ResoLogger.privilege.info("Règle sudoers installée pour l'utilisateur \(username)")
    }

    // MARK: - Uninstall

    /// Supprime la règle sudoers (restaure le comportement par défaut).
    static func uninstall() async throws {
        // Guard is a convenience check; the -f flag in `rm -f` handles the
        // "file already absent" case — removing this guard is safe.
        guard isConfigured else { return }
        // Path single-quoté POSIX pour éviter l'injection (ARC-C3)
        let destPathEscaped = posixSingleQuote(sudoersFilePath)
        try await runPrivilegedShell("/bin/rm -f \(destPathEscaped)")
        ResoLogger.privilege.info("Règle sudoers supprimée")
    }

    // MARK: - Private

    /// Échappe un path avec le single-quoting POSIX pour une utilisation sûre dans un shell.
    /// Tout caractère est littéral à l'intérieur de single quotes, sauf les single quotes elles-mêmes.
    private static func posixSingleQuote(_ path: String) -> String {
        let escaped = path.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }

    /// Valide la syntaxe du fichier sudoers via `visudo -c -f`.
    /// Lance le Process sans shell intermédiaire pour éviter toute injection.
    /// - Throws: `AppError.sudoersError` si `visudo` retourne un exit code non-zéro.
    private static func validateWithVisudo(fileURL: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/visudo")
            process.arguments = ["-c", "-f", fileURL.path]

            let outputPipe = Pipe()
            process.standardOutput = outputPipe
            process.standardError = outputPipe

            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Syntaxe invalide"
                    continuation.resume(throwing: AppError.sudoersError(
                        "visudo a rejeté le fichier sudoers : \(output)"
                    ))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    /// Exécute une commande shell avec privilèges admin via osascript.
    /// Utilisé uniquement pour l'installation/suppression du fichier sudoers.
    private static func runPrivilegedShell(_ shellCommand: String) async throws {
        // Échapper pour AppleScript (backslashes et guillemets)
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let script = "do shell script \"\(escaped)\" with administrator privileges"

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            process.terminationHandler = { proc in
                if proc.terminationStatus != 0 {
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Erreur inconnue"

                    if output.contains("User canceled") || output.contains("-128") {
                        continuation.resume(throwing: AppError.privilegeRequired)
                    } else {
                        continuation.resume(throwing: AppError.sudoersError(output))
                    }
                } else {
                    continuation.resume()
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: AppError.sudoersError(error.localizedDescription))
            }
        }
    }
}
