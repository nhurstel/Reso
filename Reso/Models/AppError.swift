import Foundation

enum AppError: LocalizedError {
    case invalidProfile(String)
    case networkApplyError(String)
    case privilegeRequired
    case encryptionError(String)
    case sudoersError(String)
    case authorizationError(String)
    case scannerError(String)

    var errorDescription: String? {
        switch self {
        case .invalidProfile(let msg):       return "Profil invalide : \(msg)"
        case .networkApplyError(let msg):    return "Opération réseau impossible : \(msg)"
        case .privilegeRequired:
            return "Droits administrateur requis. Recommencer, puis saisir le mot de passe d’un administrateur."
        case .encryptionError(let msg):      return "Chiffrement impossible : \(msg)"
        case .sudoersError(let msg):         return "Ancienne autorisation non supprimée : \(msg)"
        case .authorizationError(let msg):   return "Autorisation impossible : \(msg)"
        case .scannerError(let msg):         return "\(msg)"
        }
    }
}
