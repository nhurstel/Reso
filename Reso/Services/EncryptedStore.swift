import Foundation

// MARK: - StorageLocation
// Where the data is and which key protects it. No default value in the stores:
// a test cannot open the real profiles by accident.

struct StorageLocation: Sendable {
    let directory: URL
    let keyProvider: @Sendable () throws -> Data

    /// ~/Library/Application Support/Reso, key in the Keychain.
    static let production = StorageLocation(
        directory: (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support"))
            .appendingPathComponent("Reso", isDirectory: true),
        keyProvider: { try KeychainService.getOrCreateKey() }
    )

    /// Temporary folder and in-memory key (tests, Xcode previews).
    static func ephemeral() -> StorageLocation {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Reso-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        return StorageLocation(directory: directory, keyProvider: { key })
    }
}

// MARK: - StorageIssue

/// Storage problem to show to the user.
enum StorageIssue: Equatable, Sendable {
    /// Cannot read. Writing is blocked so as not to overwrite the file.
    case unreadable(String)
    /// Unreadable file set aside, data restored from an older copy.
    case recovered
    case writeFailed(String)
}

// MARK: - EncryptedFile
// An encrypted JSON file. Access goes through a serial queue: writes
// happen in order, and only the last pending value is written.

final class EncryptedFile<Value: Codable & Sendable>: @unchecked Sendable {

    let url: URL
    private let backupURL: URL
    private let legacyURL: URL
    private let context: Data
    private let storage: StorageLocation

    private let queue: DispatchQueue
    // Confined to `queue`
    private var isBlocked = false
    private var needsBackup = false
    // Protected by `lock`
    private let lock = NSLock()
    private var pending: Value?

    /// - Parameter name: logical name. It also authenticates the content: a history
    ///   file cannot be read as a profile file.
    init(name: String, storage: StorageLocation) {
        self.storage = storage
        url = storage.directory.appendingPathComponent("\(name).resodb")
        backupURL = storage.directory.appendingPathComponent("\(name).resodb.bak")
        // Old format, tied to the file path. It is read, then left untouched.
        legacyURL = storage.directory.appendingPathComponent("\(name).json")
        context = Data("com.reso.\(name)".utf8)
        queue = DispatchQueue(label: "com.reso.storage.\(name)", qos: .utility)
    }

    // MARK: - Reading

    /// Reads the file, otherwise its backup, otherwise the old format.
    func load() -> (value: Value?, issue: StorageIssue?) {
        queue.sync {
            isBlocked = false
            needsBackup = false
            let candidates = [url, backupURL, legacyURL].filter { FileManager.default.fileExists(atPath: $0.path) }
            var failure: Error?

            for candidate in candidates {
                do {
                    let value = try read(candidate)
                    if failure == nil {
                        needsBackup = candidate == url
                        return (value, nil)
                    }
                    try setAside(url) // the first file tried was unreadable
                    return (value, .recovered)
                } catch {
                    failure = failure ?? error
                }
            }

            guard let failure else { return (nil, nil) } // first launch
            isBlocked = true
            return (nil, .unreadable(failure.localizedDescription))
        }
    }

    private func read(_ source: URL) throws -> Value {
        let raw = try Data(contentsOf: source)
        let json: Data
        if EncryptionService.isEncrypted(raw) {
            let aad = source == legacyURL ? Data(source.path.utf8) : context
            json = try EncryptionService.decrypt(raw, key: storage.keyProvider(), aad: aad)
        } else if source == legacyURL {
            json = raw // very first versions: plain JSON
        } else {
            throw AppError.encryptionError(String(localized: "Damaged file"))
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Value.self, from: json)
    }

    // MARK: - Writing

    func save(_ value: Value, completion: @escaping @Sendable (StorageIssue?) -> Void) {
        lock.lock()
        pending = value
        lock.unlock()
        queue.async { [self] in
            guard let value = takePending() else { return } // already written with a more recent value
            guard !isBlocked else { return }                // the read problem is already reported
            do {
                try write(value)
                completion(nil)
            } catch {
                completion(.writeFailed(error.localizedDescription))
            }
        }
    }

    /// Waits for pending writes to finish (before quitting).
    func flush() {
        queue.sync {}
    }

    private func takePending() -> Value? {
        lock.lock()
        defer { pending = nil; lock.unlock() }
        return pending
    }

    private func write(_ value: Value) throws {
        let files = FileManager.default
        try files.createDirectory(at: storage.directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try EncryptionService.encrypt(encoder.encode(value), key: storage.keyProvider(), aad: context)

        // One copy per launch: the state as it was when opened.
        if needsBackup {
            try Data(contentsOf: url).write(to: backupURL, options: .atomic)
            needsBackup = false
        }
        try data.write(to: url, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    // MARK: - Starting over

    /// Sets the unreadable files aside and allows writing again.
    func startOver() throws {
        try queue.sync {
            try setAside(url)
            try setAside(backupURL)
            isBlocked = false
        }
    }

    private func setAside(_ source: URL) throws {
        guard FileManager.default.fileExists(atPath: source.path) else { return }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let name = "\(source.lastPathComponent).illisible-\(formatter.string(from: Date()))"
        try FileManager.default.moveItem(at: source, to: storage.directory.appendingPathComponent(name))
    }
}

// MARK: - EncryptedStore
// Observable, persisted collection. Every change goes through `mutate`:
// it is published once, then saved.

@MainActor
class EncryptedStore<Element: Codable & Sendable>: ObservableObject {

    @Published private(set) var items: [Element] = []
    @Published private(set) var storageIssue: StorageIssue?

    private let file: EncryptedFile<[Element]>

    init(name: String, storage: StorageLocation) {
        file = EncryptedFile(name: name, storage: storage)
        reload()
    }

    /// Location of the file, to show it in the Finder.
    var fileURL: URL { file.url }

    /// Reads the file again (new attempt after a locked Keychain, for example).
    func reload() {
        let (value, issue) = file.load()
        items = value ?? []
        storageIssue = issue
        if let issue {
            ResoLogger.profiles.error("Stockage \(file.url.lastPathComponent) : \(String(describing: issue))")
        } else {
            ResoLogger.profiles.info("\(file.url.lastPathComponent): \(items.count) item(s)")
        }
    }

    func mutate(_ change: (inout [Element]) -> Void) {
        var copy = items
        change(&copy)
        items = copy
        save()
    }

    func save() {
        file.save(items) { issue in
            Task { @MainActor [weak self] in self?.writeFinished(issue) }
        }
    }

    /// Waits until everything is written to disk.
    func flush() {
        file.flush()
    }

    /// Abandons the unreadable file (archived next to it) and starts again with an empty list.
    func startOver() {
        do {
            try file.startOver()
            storageIssue = nil
            mutate { $0 = [] }
        } catch {
            storageIssue = .writeFailed(error.localizedDescription)
        }
    }

    func dismissIssue() {
        storageIssue = nil
    }

    private func writeFinished(_ issue: StorageIssue?) {
        if let issue {
            storageIssue = issue
            ResoLogger.profiles.error("Could not write: \(String(describing: issue))")
        } else if case .writeFailed = storageIssue {
            storageIssue = nil
        }
    }
}
