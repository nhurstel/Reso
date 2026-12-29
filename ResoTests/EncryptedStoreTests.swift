import XCTest
@testable import Reso

// MARK: - EncryptedStore Tests
// Chaque test travaille dans un dossier temporaire avec une clé en mémoire :
// ni les vrais profils ni le trousseau ne sont touchés.

@MainActor
final class EncryptedStoreTests: XCTestCase {

    private func makeProfile(_ name: String) -> NetworkProfile {
        NetworkProfile(name: name, interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
    }

    private func file(_ name: String, in storage: StorageLocation) -> URL {
        storage.directory.appendingPathComponent(name)
    }

    // MARK: - Écriture

    func testSavedProfilesAreReloaded() {
        let storage = StorageLocation.ephemeral()
        let store = ProfileStore(storage: storage)
        store.add(makeProfile("Bureau"))
        store.flush()

        let reloaded = ProfileStore(storage: storage)
        XCTAssertEqual(reloaded.profiles.map(\.name), ["Bureau"])
        XCTAssertNil(reloaded.storageIssue)
    }

    func testRapidChangesKeepTheLastState() {
        let storage = StorageLocation.ephemeral()
        let store = ProfileStore(storage: storage)
        for i in 0..<200 { store.add(makeProfile("P\(i)")) }
        store.flush()

        XCTAssertEqual(ProfileStore(storage: storage).profiles.count, 200)
    }

    func testFileIsEncryptedAndPrivate() throws {
        let storage = StorageLocation.ephemeral()
        let store = ProfileStore(storage: storage)
        store.add(makeProfile("Secret"))
        store.flush()

        let url = file("profiles.resodb", in: storage)
        XCTAssertTrue(EncryptionService.isEncrypted(try Data(contentsOf: url)))
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
    }

    func testImportPublishesAllProfilesAtOnce() {
        let store = ProfileStore(storage: .ephemeral())
        store.add(contentsOf: [makeProfile("A"), makeProfile("B")])
        XCTAssertEqual(store.profiles.map(\.name), ["A", "B"])
    }

    // MARK: - Fichier illisible

    func testUnreadableFileIsNeverOverwritten() throws {
        let storage = StorageLocation.ephemeral()
        let url = file("profiles.resodb", in: storage)
        let damaged = Data("RESO".utf8) + Data(repeating: 7, count: 200)
        try damaged.write(to: url)

        let store = ProfileStore(storage: storage)
        guard case .unreadable = store.storageIssue else {
            return XCTFail("Attendu .unreadable, reçu \(String(describing: store.storageIssue))")
        }
        store.add(makeProfile("Nouveau"))
        store.flush()

        XCTAssertEqual(try Data(contentsOf: url), damaged)
    }

    func testMissingKeyNeverOverwritesProfiles() throws {
        let storage = StorageLocation.ephemeral()
        let store = ProfileStore(storage: storage)
        store.add(makeProfile("Bureau"))
        store.flush()
        let url = file("profiles.resodb", in: storage)
        let before = try Data(contentsOf: url)

        let locked = StorageLocation(directory: storage.directory) {
            throw AppError.encryptionError("trousseau verrouillé")
        }
        let blocked = ProfileStore(storage: locked)
        XCTAssertNotNil(blocked.storageIssue)
        blocked.add(makeProfile("Intrus"))
        blocked.flush()

        XCTAssertEqual(try Data(contentsOf: url), before)
    }

    func testReloadUnblocksOnceTheKeyIsAvailable() {
        let storage = StorageLocation.ephemeral()
        let store = ProfileStore(storage: storage)
        store.add(makeProfile("Bureau"))
        store.flush()

        let gate = KeyGate(provider: storage.keyProvider)
        let late = ProfileStore(storage: StorageLocation(directory: storage.directory, keyProvider: gate.key))
        XCTAssertTrue(late.profiles.isEmpty)

        gate.open()
        late.reload()
        XCTAssertEqual(late.profiles.map(\.name), ["Bureau"])
        XCTAssertNil(late.storageIssue)
    }

    func testDamagedFileIsRecoveredFromBackup() throws {
        let storage = StorageLocation.ephemeral()
        let first = ProfileStore(storage: storage)
        first.add(makeProfile("Bureau"))
        first.flush()
        // Deuxième lancement : l'état de départ est copié avant la première écriture
        let second = ProfileStore(storage: storage)
        second.add(makeProfile("Maison"))
        second.flush()

        let damaged = Data(repeating: 0, count: 300)
        try damaged.write(to: file("profiles.resodb", in: storage))

        let third = ProfileStore(storage: storage)
        XCTAssertEqual(third.profiles.map(\.name), ["Bureau"])
        guard case .recovered = third.storageIssue else {
            return XCTFail("Attendu .recovered, reçu \(String(describing: third.storageIssue))")
        }
        // Le fichier abîmé est mis de côté, pas supprimé
        let kept = try FileManager.default.contentsOfDirectory(at: storage.directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.contains("illisible") }
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(try kept.first.map { try Data(contentsOf: $0) }, damaged)
    }

    func testStartOverArchivesTheUnreadableFile() throws {
        let storage = StorageLocation.ephemeral()
        let damaged = Data(repeating: 1, count: 100)
        try damaged.write(to: file("profiles.resodb", in: storage))

        let store = ProfileStore(storage: storage)
        store.startOver()
        XCTAssertNil(store.storageIssue)
        store.add(makeProfile("Neuf"))
        store.flush()

        XCTAssertEqual(ProfileStore(storage: storage).profiles.map(\.name), ["Neuf"])
        let names = try FileManager.default.contentsOfDirectory(atPath: storage.directory.path)
        XCTAssertTrue(names.contains { $0.contains("illisible") }, "\(names)")
    }

    // MARK: - Migration depuis profiles.json

    /// Reproduit exactement l'ancien format : v2, lié au chemin du fichier.
    private func writeLegacyFile(_ profiles: [NetworkProfile], in storage: StorageLocation) throws -> (URL, Data) {
        let url = file("profiles.json", in: storage)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try EncryptionService.encrypt(
            encoder.encode(profiles), key: storage.keyProvider(), aad: Data(url.path.utf8))
        try data.write(to: url)
        return (url, data)
    }

    func testLegacyFileIsImportedAndLeftUntouched() throws {
        let storage = StorageLocation.ephemeral()
        let (legacyURL, legacyData) = try writeLegacyFile([makeProfile("Ancien")], in: storage)

        let store = ProfileStore(storage: storage)
        XCTAssertEqual(store.profiles.map(\.name), ["Ancien"])
        XCTAssertNil(store.storageIssue)
        store.add(makeProfile("Nouveau"))
        store.flush()

        XCTAssertEqual(try Data(contentsOf: legacyURL), legacyData)
        XCTAssertEqual(ProfileStore(storage: storage).profiles.map(\.name), ["Ancien", "Nouveau"])
    }

    func testPlaintextLegacyFileIsImported() throws {
        let storage = StorageLocation.ephemeral()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode([makeProfile("Clair")]).write(to: file("profiles.json", in: storage))

        XCTAssertEqual(ProfileStore(storage: storage).profiles.map(\.name), ["Clair"])
    }

    /// Le dossier personnel peut changer de nom (Assistant de migration) :
    /// les données ne doivent plus dépendre de leur chemin.
    func testDataSurvivesAFolderMove() throws {
        let storage = StorageLocation.ephemeral()
        let store = ProfileStore(storage: storage)
        store.add(makeProfile("Bureau"))
        store.flush()

        let moved = storage.directory.appendingPathExtension("moved")
        try FileManager.default.moveItem(at: storage.directory, to: moved)
        let reopened = ProfileStore(storage: StorageLocation(directory: moved, keyProvider: storage.keyProvider))
        XCTAssertEqual(reopened.profiles.map(\.name), ["Bureau"])
    }

    /// Un fichier de l'historique renommé en fichier de profils doit être refusé.
    func testFilesAreNotInterchangeable() throws {
        let storage = StorageLocation.ephemeral()
        let history = HistoryStore(storage: storage)
        history.clearHistory()
        history.flush()
        try FileManager.default.moveItem(
            at: file("history.resodb", in: storage), to: file("profiles.resodb", in: storage))

        XCTAssertNotNil(ProfileStore(storage: storage).storageIssue)
    }

    // MARK: - Trousseau

    /// Une lecture refusée ne veut pas dire « clé absente » : en créer une autre
    /// rendrait les profils définitivement illisibles.
    func testRefusedKeychainAccessNeverCreatesAKey() {
        for status in [errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed, errSecNotAvailable] {
            var stored = false
            XCTAssertThrowsError(try KeychainService.resolveKey(
                lookup: { (status, nil) }, store: { _ in stored = true }))
            XCTAssertFalse(stored, "Statut \(status)")
        }
    }

    func testMissingKeyIsCreatedOnce() throws {
        var stored: Data?
        let key = try KeychainService.resolveKey(lookup: { (errSecItemNotFound, nil) }, store: { stored = $0 })
        XCTAssertEqual(key.count, 32)
        XCTAssertEqual(stored, key)
    }

    func testExistingKeyIsReturned() throws {
        let existing = Data(repeating: 9, count: 32)
        let key = try KeychainService.resolveKey(
            lookup: { (errSecSuccess, existing) }, store: { _ in XCTFail("Ne doit rien écrire") })
        XCTAssertEqual(key, existing)
    }
}

/// Clé indisponible puis disponible (trousseau verrouillé, puis déverrouillé).
private final class KeyGate: @unchecked Sendable {
    private let provider: @Sendable () throws -> Data
    private var isOpen = false

    init(provider: @escaping @Sendable () throws -> Data) { self.provider = provider }
    func open() { isOpen = true }
    @Sendable func key() throws -> Data {
        guard isOpen else { throw AppError.encryptionError("trousseau verrouillé") }
        return try provider()
    }
}
