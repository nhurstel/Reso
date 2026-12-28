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
        case .invalidProfile(let msg):       return "Profil invalide : \(msg)"
        case .networkApplyError(let msg):    return "Erreur d'application : \(msg)"
        case .privilegeRequired:             return "Droits administrateur requis"
        case .encryptionError(let msg):      return "Erreur de chiffrement : \(msg)"
        case .sudoersError(let msg):         return "Erreur de configuration sudoers : \(msg)"
        case .scannerError(let msg):         return "Erreur du scanner : \(msg)"
        }
    }
}
