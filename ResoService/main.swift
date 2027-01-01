import Foundation

// MARK: - Reso system service
// Launched as root by launchd, on demand. Arguments, set at installation in a file
// only root can change: account identifier, then hash of the authorized app.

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
