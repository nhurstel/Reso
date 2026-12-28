import Foundation

// MARK: - StorageLocation
// Où sont les données et avec quelle clé. Sans valeur par défaut dans les stores :
// un test ne peut pas ouvrir les vrais profils par inadvertance.

struct StorageLocation: Sendable {
    let directory: URL
    let keyProvider: @Sendable () throws -> Data

    /// ~/Library/Application Support/Reso, clé dans le trousseau.
    static let production = StorageLocation(
        directory: (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support"))
            .appendingPathComponent("Reso", isDirectory: true),
        keyProvider: { try KeychainService.getOrCreateKey() }
    )

    /// Dossier temporaire et clé en mémoire (tests, aperçus Xcode).
    static func ephemeral() -> StorageLocation {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Reso-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        return StorageLocation(directory: directory, keyProvider: { key })
    }
}

// MARK: - StorageIssue

/// Problème de stockage à montrer à l'utilisateur.
enum StorageIssue: Equatable, Sendable {
    /// Lecture impossible. Les écritures sont bloquées pour ne pas écraser le fichier.
    case unreadable(String)
    /// Fichier illisible mis de côté, données reprises d'une copie plus ancienne.
    case recovered
    case writeFailed(String)
}

// MARK: - EncryptedFile
// Un fichier JSON chiffré. Les accès passent par une file série : les écritures
// arrivent dans l'ordre et seule la dernière valeur en attente est écrite.

final class EncryptedFile<Value: Codable & Sendable>: @unchecked Sendable {

    let url: URL
    private let backupURL: URL
    private let legacyURL: URL
    private let context: Data
    private let storage: StorageLocation

    private let queue: DispatchQueue
    // Confinés à `queue`
    private var isBlocked = false
    private var needsBackup = false
    // Protégé par `lock`
    private let lock = NSLock()
    private var pending: Value?

    /// - Parameter name: nom logique. Il authentifie aussi le contenu : un fichier
    ///   d'historique ne peut pas être lu comme un fichier de profils.
    init(name: String, storage: StorageLocation) {
        self.storage = storage
        url = storage.directory.appendingPathComponent("\(name).resodb")
        backupURL = storage.directory.appendingPathComponent("\(name).resodb.bak")
        // Ancien format, lié au chemin du fichier. Il est lu puis laissé intact.
        legacyURL = storage.directory.appendingPathComponent("\(name).json")
        context = Data("com.reso.\(name)".utf8)
        queue = DispatchQueue(label: "com.reso.storage.\(name)", qos: .utility)
    }

    // MARK: - Lecture

    /// Lit le fichier, sinon sa sauvegarde, sinon l'ancien format.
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
                    try setAside(url) // le premier fichier essayé était illisible
                    return (value, .recovered)
                } catch {
                    failure = failure ?? error
                }
            }

            guard let failure else { return (nil, nil) } // premier lancement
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
            json = raw // toutes premières versions : JSON en clair
        } else {
            throw AppError.encryptionError("Fichier endommagé")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Value.self, from: json)
    }

    // MARK: - Écriture

    func save(_ value: Value, completion: @escaping @Sendable (StorageIssue?) -> Void) {
        lock.lock()
        pending = value
        lock.unlock()
        queue.async { [self] in
            guard let value = takePending() else { return } // déjà écrit avec une valeur plus récente
            guard !isBlocked else { return }                // le problème de lecture est déjà signalé
            do {
                try write(value)
                completion(nil)
            } catch {
                completion(.writeFailed(error.localizedDescription))
            }
        }
    }

    /// Attend la fin des écritures en cours (avant de quitter).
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

        // Une copie par lancement : l'état tel qu'il était à l'ouverture.
        if needsBackup {
            try Data(contentsOf: url).write(to: backupURL, options: .atomic)
            needsBackup = false
        }
        try data.write(to: url, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    // MARK: - Repartir de zéro

    /// Met de côté les fichiers illisibles et autorise à nouveau l'écriture.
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
// Collection observable et persistée. Toute modification passe par `mutate` :
// elle est publiée une seule fois, puis sauvegardée.

@MainActor
class EncryptedStore<Element: Codable & Sendable>: ObservableObject {

    @Published private(set) var items: [Element] = []
    @Published private(set) var storageIssue: StorageIssue?

    private let file: EncryptedFile<[Element]>

    init(name: String, storage: StorageLocation) {
        file = EncryptedFile(name: name, storage: storage)
        reload()
    }

    /// Emplacement du fichier, pour l'afficher dans le Finder.
    var fileURL: URL { file.url }

    /// Relit le fichier (nouvel essai après un trousseau verrouillé, par exemple).
    func reload() {
        let (value, issue) = file.load()
        items = value ?? []
        storageIssue = issue
        if let issue {
            ResoLogger.profiles.error("Stockage \(file.url.lastPathComponent) : \(String(describing: issue))")
        } else {
            ResoLogger.profiles.info("\(file.url.lastPathComponent) : \(items.count) élément(s)")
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

    /// Attend que tout soit écrit sur le disque.
    func flush() {
        file.flush()
    }

    /// Abandonne le fichier illisible (archivé à côté) et repart d'une liste vide.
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
            ResoLogger.profiles.error("Écriture impossible : \(String(describing: issue))")
        } else if case .writeFailed = storageIssue {
            storageIssue = nil
        }
    }
}
