import Foundation
import CryptoKit

// MARK: - EncryptionService
// Chiffrement AES-256-GCM des données de profils.
//
// Format du fichier chiffré (v1 et v2 — structure identique) :
//   Bytes 0-3   : Magic "RESO" (identifiant de format)
//   Bytes 4-5   : Version (UInt16 big-endian)
//   Bytes 6-17  : Nonce (12 bytes pour AES-GCM)
//   Bytes 18-N  : Ciphertext + GCM tag (16 bytes de tag en fin)
//
// v1 : pas d'AAD — rétro-compatibilité lecture seule
// v2 : AAD = chemin du fichier (Data UTF-8), authentifié mais non stocké.
//      Le ciphertext est lié à son emplacement : déplacer le fichier sans
//      recalculer l'AAD provoque une erreur au déchiffrement.

enum EncryptionService {

    // MARK: - Constantes

    private static let magic: [UInt8] = [0x52, 0x45, 0x53, 0x4F] // "RESO"
    private static let v1: UInt16 = 1
    private static let v2: UInt16 = 2
    private static let headerSize = 4 + 2 + 12 // magic + version + nonce = 18 bytes
    private static let tagSize = 16 // AES-GCM authentication tag

    // MARK: - Public

    /// Chiffre les données en clair avec la clé AES-256.
    ///
    /// - Parameters:
    ///   - plaintext: Données à chiffrer.
    ///   - key: Clé AES-256 (32 bytes).
    ///   - aad: Additional Authenticated Data optionnel (ex. : chemin du fichier encodé UTF-8).
    ///          Si fourni, la version v2 est écrite ; sinon v1.
    static func encrypt(_ plaintext: Data, key: Data, aad: Data? = nil) throws -> Data {
        guard key.count == 32 else {
            throw AppError.encryptionError("Clé invalide : \(key.count) bytes (attendu 32)")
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

        // Assembler le format : magic + version + nonce + ciphertext + tag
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

    /// Déchiffre les données avec la clé AES-256.
    ///
    /// - Parameters:
    ///   - data: Données chiffrées au format Reso (v1 ou v2).
    ///   - key: Clé AES-256 (32 bytes).
    ///   - aad: Additional Authenticated Data. Requis pour les fichiers v2 (doit correspondre
    ///          exactement à l'AAD utilisé lors du chiffrement). Ignoré pour les fichiers v1.
    static func decrypt(_ data: Data, key: Data, aad: Data? = nil) throws -> Data {
        guard key.count == 32 else {
            throw AppError.encryptionError("Clé invalide : \(key.count) bytes (attendu 32)")
        }
        guard data.count > headerSize + tagSize else {
            throw AppError.encryptionError("Données chiffrées trop courtes (\(data.count) bytes)")
        }

        // Vérifier le magic
        let fileMagic = [UInt8](data[0..<4])
        guard fileMagic == magic else {
            throw AppError.encryptionError("Format de fichier invalide (magic bytes incorrects)")
        }

        // Lire la version — accepte v1 et v2
        let versionData = data[4..<6]
        let version = versionData.withUnsafeBytes { $0.load(as: UInt16.self).bigEndian }
        guard version == v1 || version == v2 else {
            throw AppError.encryptionError("Version de chiffrement non supportée : \(version)")
        }

        // Extraire nonce, ciphertext, tag
        let nonceData = data[6..<18]
        let nonce = try AES.GCM.Nonce(data: nonceData)

        let ciphertextAndTag = data[18...]
        guard ciphertextAndTag.count > tagSize else {
            throw AppError.encryptionError("Données chiffrées invalides")
        }

        let ciphertext = ciphertextAndTag.dropLast(tagSize)
        let tag = ciphertextAndTag.suffix(tagSize)

        let symmetricKey = SymmetricKey(data: key)
        let sealedBox = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)

        if version == v1 {
            return try AES.GCM.open(sealedBox, using: symmetricKey)
        } else { // v2
            guard let aad else {
                throw AppError.encryptionError("AAD requis pour déchiffrer un fichier v2 (chemin du fichier attendu)")
            }
            return try AES.GCM.open(sealedBox, using: symmetricKey, authenticating: aad)
        }
    }

    /// Vérifie si les données sont au format chiffré Reso (magic bytes "RESO").
    static func isEncrypted(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        return [UInt8](data[0..<4]) == magic
    }
}
