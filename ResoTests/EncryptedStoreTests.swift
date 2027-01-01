import XCTest
@testable import Reso

// MARK: - EncryptedStore Tests
// Each test works in a temporary folder with an in-memory key:
// neither the real profiles nor the Keychain are touched.

@MainActor
final class EncryptedStoreTests: XCTestCase {

    private func makeProfile(_ name: String) -> NetworkProfile {
        NetworkProfile(name: name, interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
    }

    private func file(_ name: String, in storage: StorageLocation) -> URL {
        storage.directory.appendingPathComponent(name)
    }

    // MARK: - Writing

    func testSavedProfilesAreReloaded() {
        let storage = StorageLocation.ephemeral()
        let store = ProfileStore(storage: storage)
        store.add(makeProfile("Office"))
        store.flush()

        let reloaded = ProfileStore(storage: storage)
        XCTAssertEqual(reloaded.profiles.map(\.name), ["Office"])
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

    // MARK: - Unreadable file

    func testUnreadableFileIsNeverOverwritten() throws {
        let storage = StorageLocation.ephemeral()
        let url = file("profiles.resodb", in: storage)
        let damaged = Data("RESO".utf8) + Data(repeating: 7, count: 200)
        try damaged.write(to: url)

        let store = ProfileStore(storage: storage)
        guard case .unreadable = store.storageIssue else {
            return XCTFail("Expected .unreadable, got \(String(describing: store.storageIssue))")
        }
        store.add(makeProfile("New"))
        store.flush()

        XCTAssertEqual(try Data(contentsOf: url), damaged)
    }

    func testMissingKeyNeverOverwritesProfiles() throws {
        let storage = StorageLocation.ephemeral()
        let store = ProfileStore(storage: storage)
        store.add(makeProfile("Office"))
        store.flush()
        let url = file("profiles.resodb", in: storage)
        let before = try Data(contentsOf: url)

        let locked = StorageLocation(directory: storage.directory) {
            throw AppError.encryptionError("Keychain locked")
        }
        let blocked = ProfileStore(storage: locked)
        XCTAssertNotNil(blocked.storageIssue)
        blocked.add(makeProfile("Intruder"))
        blocked.flush()

        XCTAssertEqual(try Data(contentsOf: url), before)
    }

    func testReloadUnblocksOnceTheKeyIsAvailable() {
        let storage = StorageLocation.ephemeral()
        let store = ProfileStore(storage: storage)
        store.add(makeProfile("Office"))
        store.flush()

        let gate = KeyGate(provider: storage.keyProvider)
        let late = ProfileStore(storage: StorageLocation(directory: storage.directory, keyProvider: gate.key))
        XCTAssertTrue(late.profiles.isEmpty)

        gate.open()
        late.reload()
        XCTAssertEqual(late.profiles.map(\.name), ["Office"])
        XCTAssertNil(late.storageIssue)
    }

    func testDamagedFileIsRecoveredFromBackup() throws {
        let storage = StorageLocation.ephemeral()
        let first = ProfileStore(storage: storage)
        first.add(makeProfile("Office"))
        first.flush()
        // Second launch: the initial state is copied before the first write
        let second = ProfileStore(storage: storage)
        second.add(makeProfile("Home"))
        second.flush()

        let damaged = Data(repeating: 0, count: 300)
        try damaged.write(to: file("profiles.resodb", in: storage))

        let third = ProfileStore(storage: storage)
        XCTAssertEqual(third.profiles.map(\.name), ["Office"])
        guard case .recovered = third.storageIssue else {
            return XCTFail("Expected .recovered, got \(String(describing: third.storageIssue))")
        }
        // The damaged file is set aside, not deleted
        let kept = try FileManager.default.contentsOfDirectory(at: storage.directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.contains("unreadable") }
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
        store.add(makeProfile("Fresh"))
        store.flush()

        XCTAssertEqual(ProfileStore(storage: storage).profiles.map(\.name), ["Fresh"])
        let names = try FileManager.default.contentsOfDirectory(atPath: storage.directory.path)
        XCTAssertTrue(names.contains { $0.contains("unreadable") }, "\(names)")
    }

    // MARK: - Migration from profiles.json

    /// Reproduces the old format exactly: v2, tied to the file path.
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
        let (legacyURL, legacyData) = try writeLegacyFile([makeProfile("Old")], in: storage)

        let store = ProfileStore(storage: storage)
        XCTAssertEqual(store.profiles.map(\.name), ["Old"])
        XCTAssertNil(store.storageIssue)
        store.add(makeProfile("New"))
        store.flush()

        XCTAssertEqual(try Data(contentsOf: legacyURL), legacyData)
        XCTAssertEqual(ProfileStore(storage: storage).profiles.map(\.name), ["Old", "New"])
    }

    func testPlaintextLegacyFileIsImported() throws {
        let storage = StorageLocation.ephemeral()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode([makeProfile("Plain")]).write(to: file("profiles.json", in: storage))

        XCTAssertEqual(ProfileStore(storage: storage).profiles.map(\.name), ["Plain"])
    }

    /// The home folder can be renamed (Migration Assistant):
    /// the data must no longer depend on its path.
    func testDataSurvivesAFolderMove() throws {
        let storage = StorageLocation.ephemeral()
        let store = ProfileStore(storage: storage)
        store.add(makeProfile("Office"))
        store.flush()

        let moved = storage.directory.appendingPathExtension("moved")
        try FileManager.default.moveItem(at: storage.directory, to: moved)
        let reopened = ProfileStore(storage: StorageLocation(directory: moved, keyProvider: storage.keyProvider))
        XCTAssertEqual(reopened.profiles.map(\.name), ["Office"])
    }

    /// A history file renamed as a profile file must be refused.
    func testFilesAreNotInterchangeable() throws {
        let storage = StorageLocation.ephemeral()
        let history = HistoryStore(storage: storage)
        history.clearHistory()
        history.flush()
        try FileManager.default.moveItem(
            at: file("history.resodb", in: storage), to: file("profiles.resodb", in: storage))

        XCTAssertNotNil(ProfileStore(storage: storage).storageIssue)
    }

    // MARK: - Keychain

    /// A refused read does not mean "no key": creating another one
    /// would make the profiles permanently unreadable.
    func testRefusedKeychainAccessNeverCreatesAKey() {
        for status in [errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed, errSecNotAvailable] {
            var stored = false
            XCTAssertThrowsError(try KeychainService.resolveKey(
                lookup: { (status, nil) }, store: { _ in stored = true }))
            XCTAssertFalse(stored, "Status \(status)")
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
            lookup: { (errSecSuccess, existing) }, store: { _ in XCTFail("Must not write anything") })
        XCTAssertEqual(key, existing)
    }
}

/// Key unavailable, then available (Keychain locked, then unlocked).
private final class KeyGate: @unchecked Sendable {
    private let provider: @Sendable () throws -> Data
    private var isOpen = false

    init(provider: @escaping @Sendable () throws -> Data) { self.provider = provider }
    func open() { isOpen = true }
    @Sendable func key() throws -> Data {
        guard isOpen else { throw AppError.encryptionError("Keychain locked") }
        return try provider()
    }
}
