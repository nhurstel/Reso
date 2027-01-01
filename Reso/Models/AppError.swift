import Foundation

enum AppError: LocalizedError {
    case invalidProfile(String)
    case networkApplyError(String)
    case privilegeRequired
    /// The change failed, and part of the previous settings could not be restored.
    case incompleteRollback(cause: String)
    case encryptionError(String)
    case sudoersError(String)
    case authorizationError(String)
    case scannerError(String)

    var errorDescription: String? {
        switch self {
        case .invalidProfile(let msg):       return String(localized: "Invalid profile: \(msg)")
        case .networkApplyError(let msg):    return String(localized: "Network operation failed: \(msg)")
        case .privilegeRequired:
            return String(localized: "Administrator rights required. Try again, then enter an administrator password.")
        case .incompleteRollback(let cause):
            return String(localized: "Previous settings partly restored. Check the interface, or apply another profile. Cause: \(cause)")
        case .encryptionError(let msg):      return String(localized: "Encryption failed: \(msg)")
        case .sudoersError(let msg):         return String(localized: "Old authorization not removed: \(msg)")
        case .authorizationError(let msg):   return String(localized: "Authorization failed: \(msg)")
        case .scannerError(let msg):         return "\(msg)"
        }
    }
}
