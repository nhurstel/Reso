import Foundation
import Security

// MARK: - PrivilegedServiceStatus

enum PrivilegedServiceStatus: Equatable, Sendable {
    /// Cette copie de Reso ne peut pas être identifiée avec certitude (macOS 13, Mac Intel, version de développement).
    case unsupported
    case notInstalled
    /// Installé pour une autre version de Reso ou un autre compte.
    case outdated
    /// Installé, mais macOS l'empêche de répondre.
    case blocked
    case active

    var isInstalled: Bool { self != .unsupported && self != .notInstalled }
}

// MARK: - PrivilegedService
// Autorisation facultative : un service root qui n'obéit qu'à cette version exacte de Reso.
// Sans certificat Apple, l'app est reconnue par l'empreinte de sa signature : l'autorisation
// est donc à renouveler à chaque version.

/// Client injectable : les tests n'installent rien et ne contactent pas le vrai service.
struct PrivilegedService: Sendable {
    var status: @Sendable () async -> PrivilegedServiceStatus
    var run: @Sendable (PrivilegedCommand) async throws -> ProcessOutput
    var install: @Sendable () async throws -> Void
    var uninstall: @Sendable () async throws -> Void

    static let live = PrivilegedService(
        status: { await PrivilegedServiceInstaller.status() },
        run: { try await PrivilegedServiceConnection.live.run($0) },
        install: { try await PrivilegedServiceInstaller.install() },
        uninstall: { try await PrivilegedServiceInstaller.uninstall() }
    )

    /// État figé, sans effet (aperçus et tests).
    static func fixed(_ status: PrivilegedServiceStatus) -> PrivilegedService {
        PrivilegedService(
            status: { status }, run: { _ in throw CancellationError() }, install: {}, uninstall: {})
    }
}

// MARK: - AppIdentity

enum AppIdentity {

    /// Empreinte de l'app en cours, ou `nil` si une autre app pourrait se faire passer pour elle.
    static let current: String? = {
        guard hasGenuineHome, #available(macOS 14, *) else { return nil }
        var code: SecCode?, file: SecStaticCode?, expected: SecRequirement?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              let info = information(of: file), let hash = hash(from: info),
              let text = PrivilegedServiceContract.requirement(hash: hash),
              SecRequirementCreateWithString(text as CFString, [], &expected) == errSecSuccess,
              // L'empreinte est lue sur le disque : confirmer que c'est celle du processus en cours.
              SecCodeCheckValidity(code, [], expected) == errSecSuccess else { return nil }
        return hash
    }()

    /// L'empreinte ne couvre pas les bibliothèques chargées. Elle ne suffit donc que si la signature
    /// limite celles-ci (`scripts/sign-app.sh`) et interdit à un autre processus de modifier la mémoire.
    static func hash(from info: [String: Any]) -> String? {
        let entitlements = info[kSecCodeInfoEntitlementsDict as String] as? [String: Any] ?? [:]
        let flags = (info[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
        guard info["LibraryConstraints"] != nil,
              flags & SecCodeSignatureFlags.runtime.rawValue != 0,
              entitlements["com.apple.security.get-task-allow"] == nil,
              let unique = info[kSecCodeInfoUnique as String] as? Data else { return nil }
        return unique.map { String(format: "%02x", $0) }.joined()
    }

    /// Une variable d'environnement peut faire lire à Reso les profils d'un autre dossier.
    private static var hasGenuineHome: Bool {
        guard let entry = getpwuid(getuid()), let path = entry.pointee.pw_dir else { return false }
        return URL(fileURLWithPath: String(cString: path)).standardizedFileURL
            == URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL
    }

    static func information(of code: SecStaticCode) -> [String: Any]? {
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation | kSecCSInternalInformation)
        guard SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess else { return nil }
        return info as? [String: Any]
    }
}

// MARK: - PrivilegedServiceConnection

struct PrivilegedServiceConnection: Sendable {

    enum Failure: LocalizedError {
        case noReply
        var errorDescription: String? { "le service Reso ne répond pas" }
    }

    /// Remplacée dans les tests par une connexion interne au processus.
    var connect: @Sendable () -> NSXPCConnection

    static let live = PrivilegedServiceConnection {
        NSXPCConnection(machServiceName: PrivilegedServiceContract.label, options: .privileged)
    }

    func ping() async -> Bool {
        (try? await call(timeout: 3) { $0.ping(reply: $1) }) ?? false
    }

    func run(_ command: PrivilegedCommand) async throws -> ProcessOutput {
        let request = try JSONEncoder().encode(command)
        // Au-delà du délai de ProcessRunner, côté service.
        return try await call(timeout: 40) { service, reply in
            service.run(request) { reply(ProcessOutput(status: $0, stdout: "", stderr: $1)) }
        }
    }

    private func call<Reply: Sendable>(
        timeout: TimeInterval,
        _ body: @escaping (PrivilegedServiceProtocol, @escaping @Sendable (Reply) -> Void) -> Void
    ) async throws -> Reply {
        let connection = connect()
        connection.remoteObjectInterface = NSXPCInterface(with: PrivilegedServiceProtocol.self)
        connection.activate()
        defer { connection.invalidate() }
        return try await withCheckedThrowingContinuation { continuation in
            let answer = SingleAnswer(continuation)
            let proxy = connection.remoteObjectProxyWithErrorHandler { answer.resume(.failure($0)) }
            guard let service = proxy as? PrivilegedServiceProtocol else {
                return answer.resume(.failure(Failure.noReply))
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { answer.resume(.failure(Failure.noReply)) }
            body(service) { answer.resume(.success($0)) }
        }
    }
}

/// Réponse, erreur et délai peuvent arriver ensemble : seul le premier compte.
private final class SingleAnswer<Reply: Sendable>: @unchecked Sendable {
    private var continuation: CheckedContinuation<Reply, Error>?
    private let lock = NSLock()

    init(_ continuation: CheckedContinuation<Reply, Error>) {
        self.continuation = continuation
    }

    func resume(_ result: Result<Reply, Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}

// MARK: - PrivilegedServiceInstaller

enum PrivilegedServiceInstaller {

    /// Emplacements du système, remplacés dans les tests.
    struct Locations {
        var tools = "/Library/PrivilegedHelperTools"
        var daemons = "/Library/LaunchDaemons"
        var legacyRule = LegacySudoersRule.path
        var launchctl = "/bin/launchctl"
        var owner = "root:wheel"

        var tool: String { "\(tools)/\(PrivilegedServiceContract.label)" }
        var daemon: String { "\(daemons)/\(PrivilegedServiceContract.label).plist" }
    }

    // MARK: - État

    static func status() async -> PrivilegedServiceStatus {
        await resolveStatus(
            identity: AppIdentity.current, uid: getuid(), locations: Locations(),
            responds: { await PrivilegedServiceConnection.live.ping() })
    }

    static func resolveStatus(
        identity: String?, uid: uid_t, locations: Locations, responds: () async -> Bool
    ) async -> PrivilegedServiceStatus {
        guard let identity else { return .unsupported }
        guard let daemon = NSDictionary(contentsOfFile: locations.daemon) else { return .notInstalled }
        guard daemon["ProgramArguments"] as? [String] == [locations.tool, "\(uid)", identity] else { return .outdated }
        return await responds() ? .active : .blocked
    }

    // MARK: - Installation

    static func install() async throws {
        guard let identity = AppIdentity.current,
              let requirement = PrivilegedServiceContract.requirement(hash: identity) else {
            throw AppError.authorizationError("cette copie de Reso ne peut pas être identifiée par macOS.")
        }
        try await runPrivileged(installScript(
            app: Bundle.main.bundleURL.path, requirement: requirement,
            daemon: try daemonDefinition(uid: getuid(), identity: identity, locations: Locations())))
        // launchd démarre le service à la première connexion.
        for _ in 0..<5 {
            if await PrivilegedServiceConnection.live.ping() {
                ResoLogger.privilege.info("Service installé")
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        throw AppError.authorizationError(
            "macOS bloque le service. L’autoriser dans Réglages Système, Général, Ouverture et extensions.")
    }

    static func daemonDefinition(uid: uid_t, identity: String, locations: Locations) throws -> String {
        let definition: [String: Any] = [
            "Label": PrivilegedServiceContract.label,
            "ProgramArguments": [locations.tool, "\(uid)", identity],
            "MachServices": [PrivilegedServiceContract.label: true],
            // Nom affiché dans Réglages Système.
            "AssociatedBundleIdentifiers": ["com.reso.app"],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: definition, format: .xml, options: 0)
        return String(decoding: data, as: UTF8.self)
    }

    /// Script exécuté en root. L'app est d'abord copiée là où seul root peut entrer, puis cette copie
    /// est vérifiée et sert de source : modifier l'app pendant l'installation ne sert à rien.
    /// Seule la partie Apple Silicon porte l'empreinte attendue. Du service, on n'installe donc que
    /// cette partie, contrôlée elle-même avec l'empreinte inscrite dans la signature de l'app.
    /// Aucune empreinte du service n'est lue avant : elle pourrait venir d'un fichier déjà remplacé.
    static func installScript(
        app: String, requirement: String, daemon: String, locations: Locations = Locations()
    ) -> String {
        let quote = ShellQuoting.posix
        let service = "system/\(PrivilegedServiceContract.label)"
        return """
        set -e; /bin/mkdir -p \(quote(locations.tools)); \
        d=$(/usr/bin/mktemp -d \(quote("\(locations.tools)/.reso.XXXXXX"))); \
        trap '/bin/rm -rf "$d"' EXIT; \
        a="$d/Reso.app"; c="$a/Contents"; m="$c/MacOS"; s="$c/_CodeSignature"; /usr/bin/ditto \(quote(app)) "$a"; \
        if [ -L "$a" ] || [ -L "$c" ] || [ -L "$m" ] || [ -L "$m/ResoService" ] || \
        [ -L "$s" ] || [ -L "$s/CodeResources" ] || \
        ! /usr/bin/codesign --verify --deep --strict --architecture arm64 -R \(quote("=\(requirement)")) "$a" || \
        ! /usr/bin/ditto --arch arm64 "$m/ResoService" "$d/thin" || \
        ! r=$(/usr/libexec/PlistBuddy -c 'Print :files2:MacOS/ResoService:requirement' "$s/CodeResources") || \
        ! /usr/bin/codesign --verify --strict --all-architectures -R "=$r" "$d/thin"; then \
        echo \(quote("L’app a été modifiée. Réinstaller Reso.")) >&2; exit 1; fi; \
        /bin/cat "$d/thin" > "$d/tool"; /usr/bin/printf '%s' \(quote(daemon)) > "$d/plist"; \
        /usr/sbin/chown \(locations.owner) "$d/tool" "$d/plist"; \
        /bin/chmod 0755 "$d/tool"; /bin/chmod 0644 "$d/plist"; \
        \(stopScript(locations)); \
        /bin/mv -f "$d/tool" \(quote(locations.tool)); /bin/mv -f "$d/plist" \(quote(locations.daemon)); \
        \(quote(locations.launchctl)) enable \(service); \
        \(quote(locations.launchctl)) bootstrap system \(quote(locations.daemon)); \
        /bin/rm -f \(quote(locations.legacyRule))
        """
    }

    // MARK: - Désinstallation

    static func uninstall() async throws {
        try await runPrivileged(uninstallScript())
        ResoLogger.privilege.info("Service supprimé")
    }

    static func uninstallScript(locations: Locations = Locations()) -> String {
        let files = [locations.daemon, locations.tool].map(ShellQuoting.posix).joined(separator: " ")
        return "\(stopScript(locations)); /bin/rm -f \(files)"
    }

    /// `bootout` rend la main avant l'arrêt complet, et `bootstrap` échoue si le service existe encore.
    private static func stopScript(_ locations: Locations) -> String {
        let launchctl = ShellQuoting.posix(locations.launchctl)
        let service = "system/\(PrivilegedServiceContract.label)"
        return """
        \(launchctl) bootout \(service) 2>/dev/null || true; i=0; \
        while [ $i -lt 50 ] && \(launchctl) print \(service) >/dev/null 2>&1; do /bin/sleep 0.1; i=$((i+1)); done
        """
    }

    private static func runPrivileged(_ script: String) async throws {
        do {
            try await PrivilegedShell.run(script)
        } catch AppError.networkApplyError(let message) {
            throw AppError.authorizationError(message)
        }
    }
}
