import Foundation

// MARK: - ResoHelperProtocol
// Protocole XPC partagé entre Reso.app et com.reso.helper
// Les deux targets incluent ce fichier via le groupe Shared/

/// Interface XPC du helper privilégié.
/// Le helper exécute les commandes réseau avec les droits root.
@objc(ResoHelperProtocol)
protocol ResoHelperProtocol {

    /// Exécute une commande networksetup avec droits root.
    /// - Parameters:
    ///   - command: Sous-commande networksetup (ex: "-setmanual", "-setdhcp")
    ///   - arguments: Arguments de la commande (interface, IP, masque, etc.)
    ///   - reply: Callback — nil si succès, message d'erreur sinon
    func executeNetworkSetup(
        command: String,
        arguments: [String],
        reply: @escaping (String?) -> Void
    )

    /// Vide le cache DNS (dscacheutil + mDNSResponder).
    /// - Parameter reply: Callback — nil si succès, message d'erreur sinon
    func flushDNSCache(reply: @escaping (String?) -> Void)

    /// Retourne la version du helper pour vérification de compatibilité.
    /// - Parameter reply: Callback avec la version (ex: "1.0")
    func getVersion(reply: @escaping (String) -> Void)
}

/// Protocole optionnel pour les callbacks du helper vers l'app.
@objc(ResoAppProtocol)
protocol ResoAppProtocol {
    func helperLog(_ message: String)
}
