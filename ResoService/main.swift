import Foundation

// MARK: - Service système de Reso
// Lancé en root par launchd, à la demande. Arguments, fixés à l'installation dans un fichier
// que seul root peut modifier : identifiant du compte, puis empreinte de l'app autorisée.

let arguments = CommandLine.arguments
guard arguments.count == 3,
      let uid = uid_t(arguments[1]),
      let requirement = PrivilegedServiceContract.requirement(hash: arguments[2]) else {
    exit(EX_USAGE)
}

let handler = PrivilegedServiceHandler(uid: uid)
let listener = NSXPCListener(machServiceName: PrivilegedServiceContract.label)
listener.setConnectionCodeSigningRequirement(requirement)
listener.delegate = handler
listener.activate()
dispatchMain()
