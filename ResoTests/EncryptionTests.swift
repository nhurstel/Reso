import XCTest
import CryptoKit
@testable import Reso

// MARK: - EncryptionTests

final class EncryptionTests: XCTestCase {

    // MARK: - Helpers

    /// Generates a random 32-byte AES-256 key.
    private func makeKey() -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }

    // MARK: - v1 backward compatibility

    func testEncryptDecryptWithoutAAD() throws {
        let key = makeKey()
        let plaintext = Data("v1 test data".utf8)

        let encrypted = try EncryptionService.encrypt(plaintext, key: key)
        let decrypted = try EncryptionService.decrypt(encrypted, key: key)

        XCTAssertEqual(decrypted, plaintext, "v1 decryption (without AAD) must return the original plaintext")
    }

    // MARK: - v2 AAD round-trip

    /// Encrypt with an AAD, decrypt with the same AAD: must succeed and return the plaintext.
    func testEncryptDecryptWithAAD() throws {
        let key = makeKey()
        let plaintext = Data("v2 test data with AAD".utf8)
        let aad = "/some/path/to/profiles.json".data(using: .utf8)!

        let encrypted = try EncryptionService.encrypt(plaintext, key: key, aad: aad)
        let decrypted = try EncryptionService.decrypt(encrypted, key: key, aad: aad)

        XCTAssertEqual(decrypted, plaintext, "v2 decryption with the right AAD must return the original plaintext")
    }

    // MARK: - v2 wrong AAD rejection

    /// Encrypt with AAD "path/a", decrypt with AAD "path/b": must throw an error.
    func testDecryptWithWrongAADFails() throws {
        let key = makeKey()
        let plaintext = Data("sensitive data".utf8)
        let aadOriginal = "path/a".data(using: .utf8)!
        let aadWrong    = "path/b".data(using: .utf8)!

        let encrypted = try EncryptionService.encrypt(plaintext, key: key, aad: aadOriginal)

        XCTAssertThrowsError(
            try EncryptionService.decrypt(encrypted, key: key, aad: aadWrong),
            "Decrypting a v2 file with a wrong AAD must throw an error"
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
        XCTAssertEqual(version, 1, "Without AAD, the version written must be 1")
    }

    func testEncryptV2WritesVersion2() throws {
        let key = makeKey()
        let plaintext = Data("test".utf8)
        let aad = "some/path".data(using: .utf8)!

        let encrypted = try EncryptionService.encrypt(plaintext, key: key, aad: aad)

        let versionBytes = encrypted[4..<6]
        let version = versionBytes.withUnsafeBytes { $0.load(as: UInt16.self).bigEndian }
        XCTAssertEqual(version, 2, "With AAD, the version written must be 2")
    }

    func testIsEncryptedDetectsMagicBytes() throws {
        let key = makeKey()
        let plaintext = Data("test".utf8)

        let encrypted = try EncryptionService.encrypt(plaintext, key: key)
        XCTAssertTrue(EncryptionService.isEncrypted(encrypted))
        XCTAssertFalse(EncryptionService.isEncrypted(plaintext))
    }
}
