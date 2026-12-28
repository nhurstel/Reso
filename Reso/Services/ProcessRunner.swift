import Foundation

// MARK: - ProcessOutput

/// Résultat d'un processus terminé.
struct ProcessOutput: Sendable {
    let status: Int32
    let stdout: String
    let stderr: String

    var succeeded: Bool { status == 0 }

    /// Message exploitable en cas d'échec : stderr s'il est renseigné, sinon stdout
    /// (`networksetup` écrit ses erreurs sur stdout).
    var message: String {
        let error = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return error.isEmpty ? stdout.trimmingCharacters(in: .whitespacesAndNewlines) : error
    }
}

// MARK: - ProcessRunnerError

enum ProcessRunnerError: LocalizedError, Equatable {
    case launchFailed(String)
    case timedOut(TimeInterval)

    var errorDescription: String? {
        switch self {
        case .launchFailed(let reason): return "Lancement impossible : \(reason)"
        case .timedOut(let seconds):    return "La commande n’a pas répondu en \(Int(seconds)) secondes"
        }
    }
}

// MARK: - ProcessEvent

/// Événement d'un processus suivi en temps réel.
enum ProcessEvent: Sendable, Equatable {
    case line(String)
    case exit(Int32)
}

// MARK: - ProcessRunner
// Point d'entrée unique pour lancer un processus : lecture continue de la sortie
// (pas de blocage au-delà des 64 Ko du pipe), délai maximal réel, annulation.

enum ProcessRunner {

    /// Exécute un binaire et attend sa fin.
    /// - Throws: `ProcessRunnerError`, ou `CancellationError` si la tâche est annulée.
    static func run(
        _ executable: String,
        _ arguments: [String],
        timeout: TimeInterval = 30
    ) async throws -> ProcessOutput {
        let session = ProcessSession(executable: executable, arguments: arguments)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                session.start(timeout: timeout) { continuation.resume(with: $0) }
            }
        } onCancel: {
            session.abort(with: CancellationError())
        }
    }

    /// Exécute un binaire et livre sa sortie ligne par ligne, dans l'ordre.
    /// Abandonner l'itération (ou annuler la tâche) arrête le processus.
    static func stream(_ executable: String, _ arguments: [String]) -> AsyncStream<ProcessEvent> {
        AsyncStream { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            // Lecture et fin de processus passent par la même file : la sortie est
            // toujours livrée avant l'événement `.exit`.
            let queue = DispatchQueue(label: "com.reso.process.stream")
            let exited = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in exited.signal() }

            do {
                try process.run()
            } catch {
                continuation.yield(.line("Erreur : \(error.localizedDescription)"))
                continuation.yield(.exit(-1))
                continuation.finish()
                return
            }

            queue.async {
                var buffer = LineBuffer()
                while true {
                    let data = pipe.fileHandleForReading.availableData
                    if data.isEmpty { break }
                    buffer.append(data).forEach { continuation.yield(.line($0)) }
                }
                if let rest = buffer.flush() { continuation.yield(.line(rest)) }
                exited.wait()
                continuation.yield(.exit(process.terminationStatus))
                continuation.finish()
            }

            continuation.onTermination = { reason in
                if case .cancelled = reason, process.isRunning { process.terminate() }
            }
        }
    }
}

// MARK: - LineBuffer

/// Reconstitue des lignes complètes à partir de fragments d'octets.
/// Découpe sur l'octet `\n` : un caractère UTF-8 coupé entre deux fragments reste intact.
struct LineBuffer {
    private var pending = Data()

    mutating func append(_ data: Data) -> [String] {
        pending.append(data)
        var lines: [String] = []
        while let newline = pending.firstIndex(of: 0x0A) {
            lines.append(Self.decode(pending[pending.startIndex..<newline]))
            pending = Data(pending[pending.index(after: newline)...])
        }
        return lines
    }

    /// Dernière ligne non terminée par un retour, s'il y en a une.
    mutating func flush() -> String? {
        defer { pending = Data() }
        return pending.isEmpty ? nil : Self.decode(pending)
    }

    private static func decode(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
    }
}

// MARK: - ProcessSession

/// État d'une exécution. Tout l'état mutable est confiné à `queue` (série).
private final class ProcessSession: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.reso.process.run")
    private let process = Process()
    private let outPipe = Pipe()
    private let errPipe = Pipe()

    private var outData = Data()
    private var errData = Data()
    private var openStreams = 2
    private var exitStatus: Int32?
    private var completion: ((Result<ProcessOutput, Error>) -> Void)?
    private var abortError: Error?

    init(executable: String, arguments: [String]) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outPipe
        process.standardError = errPipe
    }

    func start(timeout: TimeInterval, completion: @escaping (Result<ProcessOutput, Error>) -> Void) {
        queue.async { [self] in
            // Annulé avant même le lancement
            if let abortError {
                completion(.failure(abortError))
                return
            }
            self.completion = completion

            read(outPipe) { self.outData.append($0) }
            read(errPipe) { self.errData.append($0) }

            process.terminationHandler = { terminated in
                let status = terminated.terminationStatus
                self.queue.async {
                    self.exitStatus = status
                    self.finishIfComplete()
                    // Un petit-fils peut garder le pipe ouvert : ne pas l'attendre indéfiniment.
                    self.queue.asyncAfter(deadline: .now() + 1) { self.finish(status: status) }
                }
            }

            do {
                try process.run()
            } catch {
                complete(.failure(ProcessRunnerError.launchFailed(error.localizedDescription)))
                return
            }

            queue.asyncAfter(deadline: .now() + timeout) {
                self.stop(with: ProcessRunnerError.timedOut(timeout))
            }
        }
    }

    func abort(with error: Error) {
        queue.async { [self] in
            abortError = error
            stop(with: error)
        }
    }

    // MARK: - Privé (toujours sur `queue`)

    private func read(_ pipe: Pipe, append: @escaping (Data) -> Void) {
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            self.queue.async {
                if data.isEmpty {
                    self.openStreams -= 1
                    self.finishIfComplete()
                } else {
                    append(data)
                }
            }
        }
    }

    /// Rend la main tout de suite : `sudo` s'exécute en root et peut refuser le signal,
    /// l'appelant ne doit pas rester bloqué pour autant.
    private func stop(with error: Error) {
        guard completion != nil else { return }
        if process.isRunning {
            process.terminate()
            let pid = process.processIdentifier
            queue.asyncAfter(deadline: .now() + 2) {
                if self.process.isRunning { kill(pid, SIGKILL) }
            }
        }
        complete(.failure(error))
    }

    private func finishIfComplete() {
        guard openStreams == 0, let exitStatus else { return }
        finish(status: exitStatus)
    }

    private func finish(status: Int32) {
        complete(.success(ProcessOutput(
            status: status,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self)
        )))
    }

    private func complete(_ result: Result<ProcessOutput, Error>) {
        guard let completion else { return }
        self.completion = nil
        process.terminationHandler = nil   // rompt le cycle session ↔ processus
        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        completion(result)
    }
}
