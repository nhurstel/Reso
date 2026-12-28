import Foundation

enum AppError: LocalizedError {
    case invalidProfile(String)
    case networkApplyError(String)
    case privilegeRequired
    case encryptionError(String)
    case sudoersError(String)
    case scannerError(String)

    var errorDescription: String? {
        switch self {
        case .invalidProfile(let msg):       return "Profil invalide : \(msg)"
        case .networkApplyError(let msg):    return "Échec de l’opération réseau : \(msg)"
        case .privilegeRequired:             return "Droits administrateur requis"
        case .encryptionError(let msg):      return "Erreur de chiffrement : \(msg)"
        case .sudoersError(let msg):         return "Échec de la configuration de l’accès rapide : \(msg)"
        case .scannerError(let msg):         return "\(msg)"
        }
    }
}
