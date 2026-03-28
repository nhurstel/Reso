import Foundation

enum AppError: LocalizedError {
    case profileNotFound(UUID)
    case invalidProfile(String)
    case persistenceError(String)
    case networkReadError(String)
    case networkApplyError(String)
    case privilegeRequired
    case helperInstallError(String)
    case encryptionError(String)
    case importError(String)
    case diagnosticError(String)
    case autoSwitchError(String)
    case sudoersError(String)
    case scannerError(String)
    case proxyError(String)

    var errorDescription: String? {
        switch self {
        case .profileNotFound(let id):       return "Profil introuvable : \(id)"
        case .invalidProfile(let msg):       return "Profil invalide : \(msg)"
        case .persistenceError(let msg):     return "Erreur de sauvegarde : \(msg)"
        case .networkReadError(let msg):     return "Erreur de lecture réseau : \(msg)"
        case .networkApplyError(let msg):    return "Erreur d'application : \(msg)"
        case .privilegeRequired:             return "Droits administrateur requis"
        case .helperInstallError(let msg):   return "Erreur d'installation du helper : \(msg)"
        case .encryptionError(let msg):      return "Erreur de chiffrement : \(msg)"
        case .importError(let msg):          return "Erreur d'import : \(msg)"
        case .diagnosticError(let msg):      return "Erreur de diagnostic : \(msg)"
        case .autoSwitchError(let msg):      return "Erreur AutoSwitch : \(msg)"
        case .sudoersError(let msg):         return "Erreur de configuration sudoers : \(msg)"
        case .scannerError(let msg):         return "Erreur du scanner : \(msg)"
        case .proxyError(let msg):           return "Erreur proxy : \(msg)"
        }
    }
}
