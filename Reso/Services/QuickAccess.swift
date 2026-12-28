import Foundation

// MARK: - QuickAccess
// Accès rapide : une règle sudoers limitée à quelques sous-commandes de `networksetup`
// évite de saisir le mot de passe administrateur à chaque changement de profil.

enum QuickAccessStatus: Equatable, Sendable {
    case notInstalled
    /// Règle d'une ancienne version (trop large) ou qui ne fonctionne plus.
    case outdated
    case active(includesProxy: Bool)

    var isActive: Bool {
        if case .active = self { return true }
        return false
    }
}

/// Client injectable : les tests ne touchent jamais /etc/sudoers.d.
struct QuickAccess: Sendable {
    var status: @Sendable () async -> QuickAccessStatus
    /// Le paramètre indique si les proxys sont inclus.
    var install: @Sendable (Bool) async throws -> Void
    var uninstall: @Sendable () async throws -> Void

    static let live = QuickAccess(
        status: { await QuickAccessInstaller.status() },
        install: { try await QuickAccessInstaller.install(includesProxy: $0) },
        uninstall: { try await QuickAccessInstaller.uninstall() }
    )

    /// État figé, sans effet (aperçus et tests).
    static func fixed(_ status: QuickAccessStatus) -> QuickAccess {
        QuickAccess(status: { status }, install: { _ in }, uninstall: {})
    }
}

// MARK: - QuickAccessRules
// La même table produit les règles sudoers et décide si une commande peut s'en passer.

enum QuickAccessRules {

    /// À incrémenter à chaque changement des règles : les anciennes sont alors signalées.
    static let version = 2

    private static let networksetup = "/usr/sbin/networksetup"

    /// Adresses et DNS. Le `*` final reste nécessaire : le nom du service et les adresses
    /// ne sont connus qu'au moment d'appliquer un profil.
    private static let addressing = [
        "-setdhcp", "-setmanual", "-setdnsservers", "-setsearchdomains",
        "-setv6automatic", "-setv6off", "-setv6manual",
    ]
    /// Désactiver un proxy est sans risque ; en activer un permet d'intercepter le trafic web.
    private static let proxyStates = [
        "-setwebproxystate", "-setsecurewebproxystate", "-setsocksfirewallproxystate", "-setautoproxystate",
    ]
    private static let proxyChanges = [
        "-setwebproxy", "-setsecurewebproxy", "-setsocksfirewallproxy", "-setautoproxyurl", "-setproxybypassdomains",
    ]
    /// Lecture seule : sert à vérifier que la règle fonctionne.
    static let probe = PrivilegedCommand.networksetup("-listallnetworkservices", [])

    static func covers(_ command: PrivilegedCommand, includesProxy: Bool) -> Bool {
        if PrivilegedCommand.flushDNS.contains(command) || command == probe { return true }
        guard command.executable == networksetup else { return false }
        if addressing.contains(command.subcommand) { return true }
        if proxyStates.contains(command.subcommand) { return includesProxy || command.arguments.last == "off" }
        return includesProxy && proxyChanges.contains(command.subcommand)
    }

    /// Contenu du fichier sudoers. L'utilisateur est désigné par son identifiant numérique :
    /// aucun nom à échapper.
    static func lines(uid: uid_t, includesProxy: Bool) -> [String] {
        var allowed = addressing.map { "\(networksetup) \($0) *" }
        allowed += proxyStates.map { "\(networksetup) \($0) * off" }
        if includesProxy {
            allowed += proxyStates.map { "\(networksetup) \($0) * on" }
            allowed += proxyChanges.map { "\(networksetup) \($0) *" }
        }
        allowed += (PrivilegedCommand.flushDNS + [probe])
            .map { ([$0.executable] + $0.arguments).joined(separator: " ") }
        return ["# Reso - acces rapide v\(version)"] + allowed.map { "#\(uid) ALL=(root) NOPASSWD: \($0)" }
    }
}

// MARK: - QuickAccessInstaller

enum QuickAccessInstaller {

    static let directory = "/etc/sudoers.d"
    private static let fileName = "reso"
    static var filePath: String { "\(directory)/\(fileName)" }

    // MARK: - État

    /// Le fichier appartient à root et n'est pas lisible : la version installée est
    /// donc mémorisée dans les préférences au moment de l'installation.
    static func status() async -> QuickAccessStatus {
        await resolveStatus(
            fileExists: FileManager.default.fileExists(atPath: filePath),
            installedVersion: UserDefaults.standard.integer(forKey: AppSettings.quickAccessVersionKey),
            includesProxy: UserDefaults.standard.bool(forKey: AppSettings.quickAccessProxyKey),
            sudoWorks: probeSudo
        )
    }

    static func resolveStatus(
        fileExists: Bool, installedVersion: Int, includesProxy: Bool, sudoWorks: () async -> Bool
    ) async -> QuickAccessStatus {
        guard fileExists else { return .notInstalled }
        guard installedVersion == QuickAccessRules.version, await sudoWorks() else { return .outdated }
        return .active(includesProxy: includesProxy)
    }

    private static func probeSudo() async -> Bool {
        let probe = QuickAccessRules.probe
        let output = try? await ProcessRunner.run(
            "/usr/bin/sudo", ["-n", probe.executable] + probe.arguments, timeout: 5)
        return output?.succeeded ?? false
    }

    // MARK: - Installation

    static func install(includesProxy: Bool) async throws {
        let lines = QuickAccessRules.lines(uid: getuid(), includesProxy: includesProxy)
        try await runPrivileged(installScript(lines: lines))
        guard await probeSudo() else {
            throw AppError.sudoersError("la règle est installée, mais refusée par sudo. Vérifier /etc/sudoers.")
        }
        UserDefaults.standard.set(QuickAccessRules.version, forKey: AppSettings.quickAccessVersionKey)
        UserDefaults.standard.set(includesProxy, forKey: AppSettings.quickAccessProxyKey)
        ResoLogger.privilege.info("Accès rapide installé\(includesProxy ? " (proxys inclus)" : "")")
    }

    /// Script exécuté en root. Il écrit et valide lui-même les règles : à aucun moment
    /// root ne relit un fichier que l'utilisateur (ou un autre processus) peut modifier.
    static func installScript(
        lines: [String], directory: String = directory, owner: String = "root:wheel"
    ) -> String {
        let folder = ShellQuoting.posix(directory)
        let target = ShellQuoting.posix("\(directory)/\(fileName)")
        // sudo ignore les noms contenant un point : le fichier en préparation est inactif.
        let template = ShellQuoting.posix("\(directory)/.\(fileName).XXXXXX")
        let rules = lines.map(ShellQuoting.posix).joined(separator: " ")
        return """
        /bin/mkdir -p \(folder) && t=$(/usr/bin/mktemp \(template)) || exit 1; \
        trap '/bin/rm -f "$t"' EXIT; \
        /usr/bin/printf '%s\\n' \(rules) > "$t" \
        && /usr/sbin/visudo -cf "$t" 1>&2 \
        && /usr/sbin/chown \(owner) "$t" \
        && /bin/chmod 0440 "$t" \
        && /bin/mv -f "$t" \(target)
        """
    }

    // MARK: - Désinstallation

    static func uninstall() async throws {
        try await runPrivileged("/bin/rm -f \(ShellQuoting.posix(filePath))")
        guard !FileManager.default.fileExists(atPath: filePath) else {
            throw AppError.sudoersError("le fichier \(filePath) est toujours présent.")
        }
        UserDefaults.standard.removeObject(forKey: AppSettings.quickAccessVersionKey)
        UserDefaults.standard.removeObject(forKey: AppSettings.quickAccessProxyKey)
        ResoLogger.privilege.info("Accès rapide supprimé")
    }

    private static func runPrivileged(_ script: String) async throws {
        do {
            try await PrivilegedShell.run(script)
        } catch AppError.networkApplyError(let message) {
            throw AppError.sudoersError(message)
        }
    }
}
