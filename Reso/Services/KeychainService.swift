import Foundation
import os
import Security

// MARK: - KeychainService
// Secure storage of the encryption key in the macOS Keychain.

enum KeychainService {

    private static let serviceName = "com.reso.app"
    private static let accountName = "profile-encryption-key"
    private static let keyLength = 32 // AES-256 = 32 bytes

    private static let cachedKey = OSAllocatedUnfairLock<Data?>(initialState: nil)

    // MARK: - Public

    /// Gets the existing AES-256 key, or generates a new one.
    /// The key is kept in memory: the three stores query the Keychain only once.
    static func getOrCreateKey() throws -> Data {
        try cachedKey.withLock { cached in
            if let cached { return cached }
            let key = try resolveKey(lookup: lookupKey, store: storeKey)
            cached = key
            return key
        }
    }

    /// Only creates a key if the Keychain confirms there is none. After a refusal or with a
    /// locked Keychain, a new key would make existing profiles unreadable.
    static func resolveKey(
        lookup: () -> (status: OSStatus, data: Data?),
        store: (Data) throws -> Void
    ) throws -> Data {
        let result = lookup()
        switch result.status {
        case errSecSuccess:
            guard let data = result.data, data.count == keyLength else {
                throw AppError.encryptionError(String(localized: "Invalid Keychain key"))
            }
            return data
        case errSecItemNotFound:
            let key = try generateKey()
            try store(key)
            return key
        default:
            throw AppError.encryptionError(String(localized: "Keychain access denied (\(describe(result.status)))"))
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
            throw AppError.encryptionError(String(localized: "Could not generate the random key"))
        }
        return keyData
    }

    private static func storeKey(_ key: Data) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName,
            kSecValueData as String: key,
            // No kSecAttrAccessible: it only applies to the "data protection" keychain,
            // not accessible without a development team. Access is limited here by the
            // access control list of the login keychain (the app that created the key).
            kSecAttrLabel as String: "Reso profile encryption key",
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw AppError.encryptionError(String(localized: "Could not save the key (\(describe(status)))"))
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
