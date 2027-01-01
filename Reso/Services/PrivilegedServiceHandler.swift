import Foundation

// MARK: - Contract between the app and the system service

@objc(ResoPrivilegedServiceProtocol)
protocol PrivilegedServiceProtocol {
    func ping(reply: @escaping @Sendable (Bool) -> Void)
    /// - Parameter request: `PrivilegedCommand` as JSON.
    /// - Parameter reply: exit code and optional error message.
    func run(_ request: Data, reply: @escaping @Sendable (Int32, String) -> Void)
}

enum PrivilegedServiceContract {
    static let label = "com.reso.service"

    /// Only accepts the executable that has exactly this hash.
    static func requirement(hash: String) -> String? {
        guard hash.count == 40, hash.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return "cdhash H\"\(hash)\""
    }
}

// MARK: - PrivilegedServiceHandler
// Service side, hence run as root. macOS verifies the signature of the app before
// reaching this point; this file verifies the account and the command.

/// `Sendable`: XPC calls it from any thread, and nothing in it changes.
final class PrivilegedServiceHandler: NSObject, NSXPCListenerDelegate, PrivilegedServiceProtocol, Sendable {

    private let uid: uid_t

    /// - Parameter uid: account for which the authorization was given.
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
            return reply(EX_NOPERM, String(localized: "command rejected by the Reso service"))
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
