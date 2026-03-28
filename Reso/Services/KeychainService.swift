import Foundation
import Security

// MARK: - KeychainService
// Gère le stockage sécurisé de la clé de chiffrement dans le Keychain macOS.

enum KeychainService {

    private static let serviceName = "com.reso.app"
    private static let accountName = "profile-encryption-key"
    private static let keyLength = 32 // AES-256 = 32 bytes

    // MARK: - Public

    /// Récupère la clé AES-256 existante ou en génère une nouvelle.
    static func getOrCreateKey() throws -> Data {
        if let existing = try? retrieveKey() {
            return existing
        }
        let key = try generateKey()
        try storeKey(key)
        return key
    }

    /// Supprime la clé du Keychain (utile pour reset/debug).
    static func deleteKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AppError.encryptionError("Suppression clé Keychain échouée : \(status)")
        }
    }

    // MARK: - Private

    private static func generateKey() throws -> Data {
        var keyData = Data(count: keyLength)
        let result = keyData.withUnsafeMutableBytes { buffer in
            guard let baseAddress = buffer.baseAddress else { return errSecAllocate }
            return SecRandomCopyBytes(kSecRandomDefault, keyLength, baseAddress)
        }
        guard result == errSecSuccess else {
            throw AppError.encryptionError("Génération de clé aléatoire échouée")
        }
        return keyData
    }

    private static func storeKey(_ key: Data) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName,
            kSecValueData as String: key,
            // MARK: - Accessibilité Keychain
            // Choix : kSecAttrAccessibleWhenUnlocked
            // - Les données sont accessibles uniquement quand l'appareil est déverrouillé.
            // - Compromis intentionnel : plus permissif que .biometryCurrentSet ou .userPresence,
            //   mais évite les prompts biométriques répétés à chaque accès réseau.
            // - Pour les environnements à haute sécurité, envisager .biometryCurrentSet (opt-in futur).
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked,
            kSecAttrLabel as String: "Reso — Clé de chiffrement des profils",
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw AppError.encryptionError("Stockage clé Keychain échoué : \(status)")
        }
    }

    private static func retrieveKey() throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            throw AppError.encryptionError("Clé Keychain introuvable : \(status)")
        }
        return data
    }
}
