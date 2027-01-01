import Foundation

// MARK: - ProcessOutput

/// Result of a finished process.
struct ProcessOutput: Sendable {
    let status: Int32
    let stdout: String
    let stderr: String

    var succeeded: Bool { status == 0 }

    /// Useful message on failure: stderr if present, otherwise stdout
    /// (`networksetup` writes its errors to stdout).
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
        case .launchFailed(let reason): return String(localized: "Could not launch: \(reason)")
        case .timedOut(let seconds):    return String(localized: "The command did not respond within \(Int(seconds)) seconds")
        }
    }
}

// MARK: - ProcessEvent

/// Event of a process followed live.
enum ProcessEvent: Sendable, Equatable {
    case line(String)
    case exit(Int32)
}

// MARK: - ProcessRunner
// Single entry point to launch a process: continuous reading of the output
// (no blocking beyond the 64 KB of the pipe), real timeout, cancellation.

enum ProcessRunner {

    /// Runs a binary and waits for it to finish.
    /// - Throws: `ProcessRunnerError`, or `CancellationError` if the task is cancelled.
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

    /// Runs a binary and delivers its output line by line, in order.
    /// Abandoning the iteration (or cancelling the task) stops the process.
    static func stream(_ executable: String, _ arguments: [String]) -> AsyncStream<ProcessEvent> {
        AsyncStream { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            // Reading and process termination go through the same queue: the output is
            // always delivered before the `.exit` event.
            let queue = DispatchQueue(label: "com.reso.process.stream")
            let exited = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in exited.signal() }

            do {
                try process.run()
            } catch {
                continuation.yield(.line(String(localized: "Error: \(error.localizedDescription)")))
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

/// Rebuilds complete lines from fragments of bytes.
/// Splits on the `\n` byte: a UTF-8 character cut between two fragments stays intact.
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

    /// Last line without a trailing newline, if any.
    mutating func flush() -> String? {
        defer { pending = Data() }
        return pending.isEmpty ? nil : Self.decode(pending)
    }

    private static func decode(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
    }
}

// MARK: - ProcessSession

/// State of a run. All mutable state is confined to `queue` (serial).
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
            // Cancelled before it was even launched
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
                    // A grandchild can keep the pipe open: do not wait for it forever.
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

    // MARK: - Private (always on `queue`)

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

    /// Returns immediately: `sudo` runs as root and may refuse the signal,
    /// the caller must not stay blocked because of that.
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
        process.terminationHandler = nil   // breaks the session ↔ process cycle
        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        completion(result)
    }
}
