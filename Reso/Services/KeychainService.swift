import Foundation
import Security

// MARK: - KeychainService
// Gère le stockage sécurisé de la clé de chiffrement dans le Keychain macOS.

enum KeychainService {

    private static let serviceName = "com.reso.app"
    private static let accountName = "profile-encryption-key"
    private static let keyLength = 32 // AES-256 = 32 bytes

    private static let lock = NSLock()
    private static var cachedKey: Data?

    // MARK: - Public

    /// Récupère la clé AES-256 existante ou en génère une nouvelle.
    /// La clé est gardée en mémoire : les trois stores n'interrogent le trousseau qu'une fois.
    static func getOrCreateKey() throws -> Data {
        lock.lock()
        defer { lock.unlock() }
        if let cachedKey { return cachedKey }
        let key = try resolveKey(lookup: lookupKey, store: storeKey)
        cachedKey = key
        return key
    }

    /// Ne crée une clé que si le trousseau confirme qu'il n'y en a pas. Après un refus ou un
    /// trousseau verrouillé, une nouvelle clé rendrait les profils existants illisibles.
    static func resolveKey(
        lookup: () -> (status: OSStatus, data: Data?),
        store: (Data) throws -> Void
    ) throws -> Data {
        let result = lookup()
        switch result.status {
        case errSecSuccess:
            guard let data = result.data, data.count == keyLength else {
                throw AppError.encryptionError("La clé du trousseau est invalide")
            }
            return data
        case errSecItemNotFound:
            let key = try generateKey()
            try store(key)
            return key
        default:
            throw AppError.encryptionError("Accès au trousseau refusé (\(describe(result.status)))")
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
            // Pas de kSecAttrAccessible : il ne s'applique qu'au trousseau « data protection »,
            // inaccessible sans équipe de développement. L'accès est ici limité par la liste
            // de contrôle du trousseau de session (l'app qui a créé la clé).
            kSecAttrLabel as String: "Reso — Clé de chiffrement des profils",
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw AppError.encryptionError("Enregistrement de la clé impossible (\(describe(status)))")
        }
    }

    private static func describe(_ status: OSStatus) -> String {
        SecCopyErrorMessageString(status, nil) as String? ?? "code \(status)"
    }

    private static func lookupKey() -> (status: OSStatus, data: Data?) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result as? Data)
    }
}
