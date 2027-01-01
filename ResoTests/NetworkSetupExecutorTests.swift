import XCTest
@testable import Reso

// MARK: - Real execution, with a fake tool
// The commands really go through /bin/sh or a process, but the binary
// called is a script that records its arguments: the network configuration is not touched.

final class NetworkSetupExecutorTests: XCTestCase {

    private struct FakeTool {
        let path: String
        let log: URL

        /// - Parameter failingOn: subcommand that must fail.
        init(failingOn: String? = nil, status: Int = 4) throws {
            let directory = StorageLocation.ephemeral().directory
            log = directory.appendingPathComponent("log")
            let url = directory.appendingPathComponent("tool")
            path = url.path
            try """
            #!/bin/sh
            { printf '%s' "$1"; shift; for a in "$@"; do printf '|%s' "$a"; done; echo; } >> '\(log.path)'
            tail -1 '\(log.path)' | grep -q '^\(failingOn ?? "never")' || exit 0
            echo '** Error: refused by the fake tool'; exit \(status)
            """.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        }

        func command(_ arguments: String...) -> PrivilegedCommand {
            PrivilegedCommand(executable: path, arguments: arguments)
        }

        var calls: [String] {
            ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
    }

    // MARK: - Single script (administrator prompt)

    func testScriptPassesArgumentsLiterally() async throws {
        let tool = try FakeTool()
        let odd = "USB (2) $HOME `id` ; & | l'été \"x\" *"
        let script = RealNetworkSetupExecutor.script([tool.command("-a", odd)], rollback: [])
        let output = try await ProcessRunner.run("/bin/sh", ["-c", script])
        XCTAssertTrue(output.succeeded, output.message)
        XCTAssertEqual(tool.calls, ["-a|\(odd)"])
    }

    func testScriptStopsAtFirstFailureAndRollsBack() async throws {
        let tool = try FakeTool(failingOn: "-two")
        let script = RealNetworkSetupExecutor.script(
            [tool.command("-one"), tool.command("-two"), tool.command("-three")],
            rollback: [tool.command("-undo1"), tool.command("-undo2")])
        let output = try await ProcessRunner.run("/bin/sh", ["-c", script])
        XCTAssertEqual(tool.calls, ["-one", "-two", "-undo1", "-undo2"])
        XCTAssertEqual(output.status, 1)
        XCTAssertEqual(output.stderr.trimmingCharacters(in: .newlines), "** Error: refused by the fake tool")
    }

    /// The rollback used to fail in silence: the interface stayed in a mixed state without a word.
    func testScriptReportsAnIncompleteRollback() async throws {
        let tool = try FakeTool(failingOn: "-two\\|^-undo1")
        let script = RealNetworkSetupExecutor.script(
            [tool.command("-one"), tool.command("-two")], rollback: [tool.command("-undo1"), tool.command("-undo2")])
        let output = try await ProcessRunner.run("/bin/sh", ["-c", script])
        XCTAssertEqual(tool.calls, ["-one", "-two", "-undo1", "-undo2"], "the rest is still restored")
        XCTAssertEqual(output.status, PrivilegedShell.incompleteRollbackStatus)
        XCTAssertEqual(output.stderr.trimmingCharacters(in: .newlines), "** Error: refused by the fake tool")
    }

    func testPromptErrorsAreTranslated() {
        func text(_ status: Int32) -> String {
            PrivilegedShell.error(from: "0:52: execution error: ** Error: refused (\(status))").localizedDescription
        }
        XCTAssertEqual(text(1), "Network operation failed: ** Error: refused")
        XCTAssertTrue(text(PrivilegedShell.incompleteRollbackStatus).hasPrefix("Previous settings partly restored."))
        XCTAssertTrue(text(PrivilegedShell.incompleteRollbackStatus).hasSuffix("** Error: refused"))
        guard case .privilegeRequired = PrivilegedShell.error(from: "0:52: execution error: User canceled. (-128)")
        else { return XCTFail("cancelled prompt") }
    }

    // MARK: - Direct execution, then administrator prompt

    /// Replaces the prompt: runs the script without privileges and records the requests.
    private final class FakePrompt: @unchecked Sendable {
        private(set) var scripts: [String] = []

        func run(_ script: String) async throws {
            scripts.append(script)
            let output = try await ProcessRunner.run("/bin/sh", ["-c", script])
            guard output.succeeded else { throw AppError.networkApplyError(output.message) }
        }
    }

    private let prompt = FakePrompt()
    private var executor: RealNetworkSetupExecutor {
        let prompt = prompt
        return RealNetworkSetupExecutor(runAsAdministrator: { try await prompt.run($0) })
    }

    func testAllowedCommandsRunInOrderWithoutPrompt() async throws {
        let tool = try FakeTool()
        try await executor.execute([tool.command("-one", "Wi-Fi"), tool.command("-two")], rollback: [])
        XCTAssertEqual(tool.calls, ["-one|Wi-Fi", "-two"])
        XCTAssertEqual(prompt.scripts, [])
    }

    func testFailureRollsBackAndReportsTheOriginalErrorWithoutPrompt() async throws {
        let tool = try FakeTool(failingOn: "-two")
        await XCTAssertThrowsErrorAsync(try await executor.execute(
            [tool.command("-one"), tool.command("-two"), tool.command("-three")],
            rollback: [tool.command("-undo")])) { error in
            XCTAssertTrue(error.localizedDescription.contains("refused by the fake tool"), error.localizedDescription)
        }
        XCTAssertEqual(tool.calls, ["-one", "-two", "-undo"])
        XCTAssertEqual(prompt.scripts, [])
    }

    func testIncompleteRollbackIsReportedWithTheOriginalCause() async throws {
        let tool = try FakeTool(failingOn: "-two\\|^-undo1")
        await XCTAssertThrowsErrorAsync(try await executor.execute(
            [tool.command("-one"), tool.command("-two")],
            rollback: [tool.command("-undo1"), tool.command("-undo2")])) { error in
            XCTAssertTrue(error.localizedDescription.hasPrefix("Previous settings partly restored."), "\(error)")
            XCTAssertTrue(error.localizedDescription.contains("refused by the fake tool"), "\(error)")
        }
        XCTAssertEqual(tool.calls, ["-one", "-two", "-undo1", "-undo2"])
    }

    /// Standard account, or "Require an administrator password" option turned on.
    /// The fake tool also refuses with the prompt: the direct attempt and the batch are both visible.
    func testRefusalRunsTheWholeBatchWithASinglePrompt() async throws {
        let tool = try FakeTool(failingOn: "-one", status: 14)
        let commands = [tool.command("-one"), tool.command("-two")]
        let rollback = [tool.command("-undo")]
        await XCTAssertThrowsErrorAsync(try await executor.execute(commands, rollback: rollback))
        XCTAssertEqual(prompt.scripts, [RealNetworkSetupExecutor.script(commands, rollback: rollback)])
        XCTAssertEqual(tool.calls, ["-one", "-one", "-undo"])
    }

    /// After a first change, a refusal is a failure: the batch is not run again.
    func testLateRefusalRollsBackInsteadOfPrompting() async throws {
        let tool = try FakeTool(failingOn: "-two", status: 14)
        await XCTAssertThrowsErrorAsync(try await executor.execute(
            [tool.command("-one"), tool.command("-two")], rollback: [tool.command("-undo")]))
        XCTAssertEqual(tool.calls, ["-one", "-two", "-undo"])
        XCTAssertEqual(prompt.scripts, [])
    }

    /// Restarting mDNSResponder always requires root: no point in trying without it.
    func testCommandsThatNeedRootGoStraightToThePrompt() async throws {
        let tool = try FakeTool()
        let command = PrivilegedCommand(executable: tool.path, arguments: ["-one"], needsRoot: true)
        try await executor.execute([command], rollback: [])
        XCTAssertEqual(prompt.scripts.count, 1)
        XCTAssertEqual(tool.calls, ["-one"])
        XCTAssertTrue(PrivilegedCommand.flushDNS.contains { $0.needsRoot })
    }

    /// Service installed: it replaces the prompt, for the whole batch.
    func testServiceReplacesThePromptWhenActive() async throws {
        let refused = try FakeTool(failingOn: "-one", status: 14), accepted = try FakeTool()
        var executor = executor
        executor.service = .fixed(.active)
        executor.service.run = { try await ProcessRunner.run(accepted.path, $0.arguments) }
        try await executor.execute([refused.command("-one"), refused.command("-two")], rollback: [])
        XCTAssertEqual(refused.calls, ["-one"])
        XCTAssertEqual(accepted.calls, ["-one", "-two"])
        XCTAssertEqual(prompt.scripts, [])
    }

    func testPromptRemainsWhenTheServiceCannotBeUsed() async throws {
        let tool = try FakeTool()
        let command = PrivilegedCommand(executable: tool.path, arguments: ["-one"], needsRoot: true)
        for (index, status) in [PrivilegedServiceStatus.unsupported, .notInstalled, .outdated, .blocked].enumerated() {
            var executor = executor
            executor.service = .fixed(status)
            try await executor.execute([command], rollback: [])
            XCTAssertEqual(prompt.scripts.count, index + 1, "\(status)")
        }
    }

    func testControlCharactersAreRefusedBeforeRunning() async throws {
        let tool = try FakeTool()
        await XCTAssertThrowsErrorAsync(try await executor.execute([tool.command("-one", "a\nb")], rollback: []))
        XCTAssertEqual(tool.calls, [])
        XCTAssertEqual(prompt.scripts, [])
    }

    /// Real tool, nonexistent service: no setting can change.
    /// Depending on the account, macOS refuses access (expected code) or the service name.
    func testRealToolReportsARefusalWithTheExpectedStatus() async throws {
        let output = try await ProcessRunner.run(
            "/usr/sbin/networksetup", ["-setdnsservers", "Reso-Nonexistent-Service", "192.0.2.1"])
        XCTAssertFalse(output.succeeded)
        XCTAssertEqual(
            output.status == RealNetworkSetupExecutor.refusedStatus,
            output.message.contains("requires admin privileges"), output.message)
    }
}

// MARK: - ProcessRunner Tests

final class ProcessRunnerTests: XCTestCase {

    func testSeparatesOutputAndStatus() async throws {
        let output = try await ProcessRunner.run("/bin/sh", ["-c", "echo output; echo error >&2; exit 3"])
        XCTAssertEqual(output.stdout, "output\n")
        XCTAssertEqual(output.message, "error")
        XCTAssertEqual(output.status, 3)
    }

    /// Beyond 64 KB, an unread pipe blocks the process forever.
    func testLargeOutputDoesNotBlock() async throws {
        let output = try await ProcessRunner.run("/bin/sh", ["-c", "head -c 500000 /dev/zero | tr '\\0' x"], timeout: 10)
        XCTAssertEqual(output.stdout.count, 500_000)
    }

    func testTimeoutReturnsOnTime() async {
        let start = Date()
        await XCTAssertThrowsErrorAsync(try await ProcessRunner.run("/bin/sleep", ["15"], timeout: 0.3)) { error in
            XCTAssertEqual(error as? ProcessRunnerError, .timedOut(0.3))
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    /// A root process launched by sudo ignores our signals: the call returns anyway.
    func testTimeoutReturnsEvenIfTheProcessIgnoresSignals() async {
        let start = Date()
        await XCTAssertThrowsErrorAsync(try await ProcessRunner.run(
            "/bin/sh", ["-c", "trap '' TERM; sleep 4"], timeout: 0.3))
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    func testCancellationStopsWaiting() async {
        let start = Date()
        let task = Task { try await ProcessRunner.run("/bin/sleep", ["15"]) }
        try? await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await XCTAssertThrowsErrorAsync(try await task.value) { XCTAssertTrue($0 is CancellationError, "\($0)") }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    func testMissingExecutable() async {
        await XCTAssertThrowsErrorAsync(try await ProcessRunner.run("/does/not/exist", []))
    }
}
