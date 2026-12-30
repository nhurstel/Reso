import Foundation

// MARK: - Contrat entre l'app et le service système

@objc(ResoPrivilegedServiceProtocol)
protocol PrivilegedServiceProtocol {
    func ping(reply: @escaping @Sendable (Bool) -> Void)
    /// - Parameter request: `PrivilegedCommand` en JSON.
    /// - Parameter reply: code de sortie et message d'erreur éventuel.
    func run(_ request: Data, reply: @escaping @Sendable (Int32, String) -> Void)
}

enum PrivilegedServiceContract {
    static let label = "com.reso.service"

    /// N'accepte que l'exécutable qui a exactement cette empreinte.
    static func requirement(hash: String) -> String? {
        guard hash.count == 40, hash.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return "cdhash H\"\(hash)\""
    }
}

// MARK: - PrivilegedServiceHandler
// Côté service, donc exécuté en root. La signature de l'app est vérifiée par macOS avant
// d'arriver ici ; le compte et la commande le sont par ce fichier.

final class PrivilegedServiceHandler: NSObject, NSXPCListenerDelegate, PrivilegedServiceProtocol {

    private let uid: uid_t

    /// - Parameter uid: compte pour lequel l'autorisation a été donnée.
    init(uid: uid_t) {
        self.uid = uid
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard connection.effectiveUserIdentifier == uid else { return false }
        connection.exportedInterface = NSXPCInterface(with: PrivilegedServiceProtocol.self)
        connection.exportedObject = self
        connection.activate()
        return true
    }

    func ping(reply: @escaping @Sendable (Bool) -> Void) {
        reply(true)
    }

    func run(_ request: Data, reply: @escaping @Sendable (Int32, String) -> Void) {
        guard let command = try? JSONDecoder().decode(PrivilegedCommand.self, from: request),
              command.isAllowedInService else {
            return reply(EX_NOPERM, "commande refusée par le service Reso")
        }
        Task {
            do {
                let output = try await ProcessRunner.run(command.executable, command.arguments)
                reply(output.status, output.succeeded ? "" : output.message)
            } catch {
                reply(EX_OSERR, error.localizedDescription)
            }
        }
    }
}
