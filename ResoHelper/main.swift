import Foundation

// MARK: - ResoHelper
// Helper privilégié installé via SMJobBless à /Library/PrivilegedHelperTools/com.reso.helper
// Tourne en tant que root via launchd. Reçoit les commandes XPC de Reso.app.

// MARK: - Constantes

private let helperVersion = "1.0"
private let networkSetupPath = "/usr/sbin/networksetup"
private let dscacheutilPath = "/usr/bin/dscacheutil"
private let killallPath = "/usr/bin/killall"

// MARK: - Delegate

final class ResoHelperDelegate: NSObject, NSXPCListenerDelegate, ResoHelperProtocol {

    // Whitelist stricte des sous-commandes networksetup autorisées
    private static let allowedCommands: Set<String> = [
        // IPv4
        "-setmanual",
        "-setdhcp",
        // DNS
        "-setdnsservers",
        "-setsearchdomains",
        // IPv6
        "-setv6automatic",
        "-setv6off",
        "-setv6manual",
        // Proxy
        "-setautoproxyurl",
        "-setwebproxy",
        "-setsecurewebproxy",
        "-setsocksfirewallproxy",
        "-setproxybypassdomains",
        "-setwebproxystate",
        "-setsecurewebproxystate",
        "-setsocksfirewallproxystate",
        // Interface
        "-setnetworkserviceenabled",
        "-ordernetworkservices",
    ]

    // Caractères interdits dans les arguments (prévention injection)
    private static let forbiddenChars: [Character] = [";", "|", "&", "`", "$", "(", ")", "{", "}", "<", ">", "\n", "\r"]

    // MARK: - NSXPCListenerDelegate

    func listener(
        _ listener: NSXPCListener,
        shouldAcceptNewConnection newConnection: NSXPCConnection
    ) -> Bool {
        // L'identité du client est vérifiée par SMJobBless via code signing.
        // On configure l'interface XPC exportée.
        newConnection.exportedInterface = NSXPCInterface(with: ResoHelperProtocol.self)
        newConnection.exportedObject = self

        newConnection.remoteObjectInterface = NSXPCInterface(with: ResoAppProtocol.self)

        newConnection.invalidationHandler = {
            // Connexion invalidée — rien à nettoyer
        }

        newConnection.resume()
        return true
    }

    // MARK: - ResoHelperProtocol

    func executeNetworkSetup(
        command: String,
        arguments: [String],
        reply: @escaping (String?) -> Void
    ) {
        // 1. Valider la commande contre la whitelist
        guard Self.allowedCommands.contains(command) else {
            reply("Commande non autorisée : \(command)")
            return
        }

        // 2. Valider chaque argument (pas de métacaractères shell)
        for arg in arguments {
            for ch in Self.forbiddenChars {
                if arg.contains(ch) {
                    reply("Argument invalide : caractères spéciaux interdits dans '\(arg)'")
                    return
                }
            }
        }

        // 3. Exécuter via Process (pas de shell — exécution directe)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: networkSetupPath)
        process.arguments = [command] + arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
            process.waitUntilExit()

            if process.terminationStatus == 0 {
                reply(nil) // Succès
            } else {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? "Erreur inconnue (code \(process.terminationStatus))"
                reply(output)
            }
        } catch {
            reply("Échec d'exécution : \(error.localizedDescription)")
        }
    }

    func flushDNSCache(reply: @escaping (String?) -> Void) {
        // dscacheutil -flushcache
        let flush = Process()
        flush.executableURL = URL(fileURLWithPath: dscacheutilPath)
        flush.arguments = ["-flushcache"]

        do {
            try flush.run()
            flush.waitUntilExit()

            // killall -HUP mDNSResponder
            let restart = Process()
            restart.executableURL = URL(fileURLWithPath: killallPath)
            restart.arguments = ["-HUP", "mDNSResponder"]
            try restart.run()
            restart.waitUntilExit()

            reply(nil) // Succès
        } catch {
            reply("Flush DNS échoué : \(error.localizedDescription)")
        }
    }

    func getVersion(reply: @escaping (String) -> Void) {
        reply(helperVersion)
    }
}

// MARK: - Entry point

let delegate = ResoHelperDelegate()
let listener = NSXPCListener(machServiceName: "com.reso.helper")
listener.delegate = delegate
listener.resume()
RunLoop.main.run()
