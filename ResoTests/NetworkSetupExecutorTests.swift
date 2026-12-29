import XCTest
@testable import Reso

// MARK: - Exécution réelle, avec un faux outil
// Les commandes passent vraiment par /bin/sh ou par un processus, mais le binaire
// appelé est un script qui note ses arguments : la configuration réseau n'est pas touchée.

final class NetworkSetupExecutorTests: XCTestCase {

    private struct FakeTool {
        let path: String
        let log: URL

        /// - Parameter failingOn: sous-commande qui doit échouer.
        init(failingOn: String? = nil) throws {
            let directory = StorageLocation.ephemeral().directory
            log = directory.appendingPathComponent("log")
            let url = directory.appendingPathComponent("tool")
            path = url.path
            try """
            #!/bin/sh
            { printf '%s' "$1"; shift; for a in "$@"; do printf '|%s' "$a"; done; echo; } >> '\(log.path)'
            tail -1 '\(log.path)' | grep -q '^\(failingOn ?? "jamais")' || exit 0
            echo '** Error: refusé par le faux outil'; exit 4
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

    // MARK: - Script unique (invite administrateur)

    func testScriptPassesArgumentsLiterally() async throws {
        let tool = try FakeTool()
        let odd = "USB (2) $HOME `id` ; & | l'été \"x\" *"
        let script = RealNetworkSetupExecutor.script([tool.command("-a", odd)], rollback: [])
        let output = try await ProcessRunner.run("/bin/sh", ["-c", script])
        XCTAssertTrue(output.succeeded, output.message)
        XCTAssertEqual(tool.calls, ["-a|\(odd)"])
    }

    func testScriptStopsAtFirstFailureAndRollsBack() async throws {
        let tool = try FakeTool(failingOn: "-deux")
        let script = RealNetworkSetupExecutor.script(
            [tool.command("-un"), tool.command("-deux"), tool.command("-trois")],
            rollback: [tool.command("-retour1"), tool.command("-retour2")])
        let output = try await ProcessRunner.run("/bin/sh", ["-c", script])
        XCTAssertEqual(tool.calls, ["-un", "-deux", "-retour1", "-retour2"])
        XCTAssertEqual(output.status, 1)
        XCTAssertEqual(output.stderr.trimmingCharacters(in: .newlines), "** Error: refusé par le faux outil")
    }

    // MARK: - Commandes successives (accès rapide)

    /// `env` remplace `sudo -n` : même forme d'appel, aucun privilège.
    private let executor = RealNetworkSetupExecutor(sudo: ["/usr/bin/env"])

    func testSudoModeRunsCommandsInOrder() async throws {
        let tool = try FakeTool()
        try await executor.execute([tool.command("-un", "Wi-Fi"), tool.command("-deux")], rollback: [], mode: .sudo)
        XCTAssertEqual(tool.calls, ["-un|Wi-Fi", "-deux"])
    }

    func testSudoModeRollsBackAndReportsTheOriginalError() async throws {
        let tool = try FakeTool(failingOn: "-deux")
        await XCTAssertThrowsErrorAsync(try await executor.execute(
            [tool.command("-un"), tool.command("-deux"), tool.command("-trois")],
            rollback: [tool.command("-retour")], mode: .sudo)) { error in
            XCTAssertTrue(error.localizedDescription.contains("refusé par le faux outil"), error.localizedDescription)
        }
        XCTAssertEqual(tool.calls, ["-un", "-deux", "-retour"])
    }

    func testControlCharactersAreRefusedBeforeRunning() async throws {
        let tool = try FakeTool()
        await XCTAssertThrowsErrorAsync(try await executor.execute(
            [tool.command("-un", "a\nb")], rollback: [], mode: .sudo))
        XCTAssertEqual(tool.calls, [])
    }
}

// MARK: - ProcessRunner Tests

final class ProcessRunnerTests: XCTestCase {

    func testSeparatesOutputAndStatus() async throws {
        let output = try await ProcessRunner.run("/bin/sh", ["-c", "echo sortie; echo erreur >&2; exit 3"])
        XCTAssertEqual(output.stdout, "sortie\n")
        XCTAssertEqual(output.message, "erreur")
        XCTAssertEqual(output.status, 3)
    }

    /// Au-delà de 64 Ko, un pipe non lu bloque le processus pour toujours.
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

    /// Un processus root lancé par sudo ignore nos signaux : on rend quand même la main.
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
        await XCTAssertThrowsErrorAsync(try await ProcessRunner.run("/nexiste/pas", []))
    }

    func testStreamDeliversLinesThenExit() async {
        var events: [ProcessEvent] = []
        for await event in ProcessRunner.stream("/bin/sh", ["-c", "echo un; echo deux >&2; printf trois; exit 2"]) {
            events.append(event)
        }
        XCTAssertEqual(events, [.line("un"), .line("deux"), .line("trois"), .exit(2)])
    }

    func testLineBufferKeepsSplitCharactersIntact() {
        var buffer = LineBuffer()
        let bytes = Data("é1\nà".utf8)
        XCTAssertEqual(buffer.append(bytes.prefix(1)), [])
        XCTAssertEqual(buffer.append(bytes.dropFirst(1)), ["é1"])
        XCTAssertEqual(buffer.flush(), "à")
        XCTAssertNil(buffer.flush())
    }
}
