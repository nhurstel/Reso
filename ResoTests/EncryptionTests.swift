import XCTest
import CryptoKit
@testable import Reso

// MARK: - EncryptionTests

final class EncryptionTests: XCTestCase {

    // MARK: - Helpers

    /// Génère une clé AES-256 aléatoire de 32 bytes.
    private func makeKey() -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }

    // MARK: - v1 backward compatibility

    func testEncryptDecryptWithoutAAD() throws {
        let key = makeKey()
        let plaintext = Data("données de test v1".utf8)

        let encrypted = try EncryptionService.encrypt(plaintext, key: key)
        let decrypted = try EncryptionService.decrypt(encrypted, key: key)

        XCTAssertEqual(decrypted, plaintext, "Le déchiffrement v1 (sans AAD) doit restituer le plaintext original")
    }

    // MARK: - v2 AAD round-trip

    /// Chiffrer avec AAD, déchiffrer avec le même AAD — doit réussir et restituer le plaintext.
    func testEncryptDecryptWithAAD() throws {
        let key = makeKey()
        let plaintext = Data("données de test v2 avec AAD".utf8)
        let aad = "/some/path/to/profiles.json".data(using: .utf8)!

        let encrypted = try EncryptionService.encrypt(plaintext, key: key, aad: aad)
        let decrypted = try EncryptionService.decrypt(encrypted, key: key, aad: aad)

        XCTAssertEqual(decrypted, plaintext, "Le déchiffrement v2 avec le bon AAD doit restituer le plaintext original")
    }

    // MARK: - v2 wrong AAD rejection

    /// Chiffrer avec AAD "path/a", déchiffrer avec AAD "path/b" — doit lever une erreur.
    func testDecryptWithWrongAADFails() throws {
        let key = makeKey()
        let plaintext = Data("données sensibles".utf8)
        let aadOriginal = "path/a".data(using: .utf8)!
        let aadWrong    = "path/b".data(using: .utf8)!

        let encrypted = try EncryptionService.encrypt(plaintext, key: key, aad: aadOriginal)

        XCTAssertThrowsError(
            try EncryptionService.decrypt(encrypted, key: key, aad: aadWrong),
            "Déchiffrer un fichier v2 avec un AAD incorrect doit lever une erreur"
        )
    }

    // MARK: - Format verification

    func testEncryptV1WritesVersion1() throws {
        let key = makeKey()
        let plaintext = Data("test".utf8)

        let encrypted = try EncryptionService.encrypt(plaintext, key: key)

        // Bytes 4-5 = version (UInt16 big-endian)
        let versionBytes = encrypted[4..<6]
        let version = versionBytes.withUnsafeBytes { $0.load(as: UInt16.self).bigEndian }
        XCTAssertEqual(version, 1, "Sans AAD, la version écrite doit être 1")
    }

    func testEncryptV2WritesVersion2() throws {
        let key = makeKey()
        let plaintext = Data("test".utf8)
        let aad = "some/path".data(using: .utf8)!

        let encrypted = try EncryptionService.encrypt(plaintext, key: key, aad: aad)

        let versionBytes = encrypted[4..<6]
        let version = versionBytes.withUnsafeBytes { $0.load(as: UInt16.self).bigEndian }
        XCTAssertEqual(version, 2, "Avec AAD, la version écrite doit être 2")
    }

    func testIsEncryptedDetectsMagicBytes() throws {
        let key = makeKey()
        let plaintext = Data("test".utf8)

        let encrypted = try EncryptionService.encrypt(plaintext, key: key)
        XCTAssertTrue(EncryptionService.isEncrypted(encrypted))
        XCTAssertFalse(EncryptionService.isEncrypted(plaintext))
    }
}
