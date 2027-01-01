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

}

// MARK: - ProcessSession

/// State of a run. All mutable state is confined to `queue` (serial).
private final class ProcessSession: @unchecked Sendable {
    typealias Completion = @Sendable (Result<ProcessOutput, Error>) -> Void

    private let queue = DispatchQueue(label: "com.reso.process.run")
    private let process = Process()
    private let outPipe = Pipe()
    private let errPipe = Pipe()

    private var outData = Data()
    private var errData = Data()
    private var openStreams = 2
    private var exitStatus: Int32?
    private var completion: Completion?
    private var abortError: Error?

    init(executable: String, arguments: [String]) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outPipe
        process.standardError = errPipe
    }

    func start(timeout: TimeInterval, completion: @escaping Completion) {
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

    private func read(_ pipe: Pipe, append: @escaping @Sendable (Data) -> Void) {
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
