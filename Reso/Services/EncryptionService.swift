import Foundation
import CryptoKit

// MARK: - EncryptionService
// AES-256-GCM encryption of the profile data.
//
// Encrypted file format (v1 and v2, same structure):
//   Bytes 0-3   : Magic "RESO" (format identifier)
//   Bytes 4-5   : Version (UInt16 big-endian)
//   Bytes 6-17  : Nonce (12 bytes for AES-GCM)
//   Bytes 18-N  : Ciphertext + GCM tag (16-byte tag at the end)
//
// v1: no AAD, read only for backward compatibility
// v2: AAD authenticated but not stored, provided by the caller. It ties the content to its
//     role: logical file name (.resodb) or full path (old .json files).

enum EncryptionService {

    // MARK: - Constants

    private static let magic: [UInt8] = [0x52, 0x45, 0x53, 0x4F] // "RESO"
    private static let v1: UInt16 = 1
    private static let v2: UInt16 = 2
    private static let headerSize = 4 + 2 + 12 // magic + version + nonce = 18 bytes
    private static let tagSize = 16 // AES-GCM authentication tag

    // MARK: - Public

    /// Encrypts plain data with the AES-256 key.
    ///
    /// - Parameters:
    ///   - plaintext: Data to encrypt.
    ///   - key: AES-256 key (32 bytes).
    ///   - aad: Optional Additional Authenticated Data (e.g. logical file name).
    ///          If provided, version v2 is written; otherwise v1.
    static func encrypt(_ plaintext: Data, key: Data, aad: Data? = nil) throws -> Data {
        guard key.count == 32 else {
            throw AppError.encryptionError(String(localized: "Invalid key: \(key.count) bytes instead of 32"))
        }

        let symmetricKey = SymmetricKey(data: key)
        let sealedBox: AES.GCM.SealedBox
        let fileVersion: UInt16

        if let aad {
            sealedBox = try AES.GCM.seal(plaintext, using: symmetricKey, authenticating: aad)
            fileVersion = v2
        } else {
            sealedBox = try AES.GCM.seal(plaintext, using: symmetricKey)
            fileVersion = v1
        }

        // Assemble the format: magic + version + nonce + ciphertext + tag
        var output = Data(capacity: headerSize + sealedBox.ciphertext.count + tagSize)

        // Magic
        output.append(contentsOf: magic)

        // Version
        var versionBE = fileVersion.bigEndian
        withUnsafeBytes(of: &versionBE) { output.append(contentsOf: $0) }

        // Nonce (12 bytes)
        output.append(sealedBox.nonce.withUnsafeBytes { Data($0) })

        // Ciphertext
        output.append(sealedBox.ciphertext)

        // Tag (16 bytes)
        output.append(sealedBox.tag)

        return output
    }

    /// Decrypts the data with the AES-256 key.
    ///
    /// - Parameters:
    ///   - data: Encrypted data in the Reso format (v1 or v2).
    ///   - key: AES-256 key (32 bytes).
    ///   - aad: Additional Authenticated Data. Required for v2 files (must exactly match
    ///          the AAD used for encryption). Ignored for v1 files.
    static func decrypt(_ data: Data, key: Data, aad: Data? = nil) throws -> Data {
        guard key.count == 32 else {
            throw AppError.encryptionError(String(localized: "Invalid key: \(key.count) bytes instead of 32"))
        }
        guard data.count > headerSize + tagSize else {
            throw AppError.encryptionError(String(localized: "Encrypted data too short (\(data.count) bytes)"))
        }

        // Check the magic
        let fileMagic = [UInt8](data[0..<4])
        guard fileMagic == magic else {
            throw AppError.encryptionError(String(localized: "Invalid file format (wrong signature)"))
        }

        // Read the version: accepts v1 and v2
        let versionData = data[4..<6]
        let version = versionData.withUnsafeBytes { $0.load(as: UInt16.self).bigEndian }
        guard version == v1 || version == v2 else {
            throw AppError.encryptionError(String(localized: "Unsupported encryption version: \(version)"))
        }

        // Extract nonce, ciphertext, tag
        let nonceData = data[6..<18]
        let nonce = try AES.GCM.Nonce(data: nonceData)

        let ciphertextAndTag = data[18...]
        guard ciphertextAndTag.count > tagSize else {
            throw AppError.encryptionError(String(localized: "Invalid encrypted data"))
        }

        let ciphertext = ciphertextAndTag.dropLast(tagSize)
        let tag = ciphertextAndTag.suffix(tagSize)

        let symmetricKey = SymmetricKey(data: key)
        let sealedBox = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)

        if version == v1 {
            return try AES.GCM.open(sealedBox, using: symmetricKey)
        } else { // v2
            guard let aad else {
                throw AppError.encryptionError(String(localized: "Authentication data (AAD) required to decrypt a version 2 file"))
            }
            return try AES.GCM.open(sealedBox, using: symmetricKey, authenticating: aad)
        }
    }

    /// Whether the data is in the encrypted Reso format (magic bytes "RESO").
    static func isEncrypted(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        return [UInt8](data[0..<4]) == magic
    }
}
