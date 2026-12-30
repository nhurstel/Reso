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
        init(failingOn: String? = nil, status: Int = 4) throws {
            let directory = StorageLocation.ephemeral().directory
            log = directory.appendingPathComponent("log")
            let url = directory.appendingPathComponent("tool")
            path = url.path
            try """
            #!/bin/sh
            { printf '%s' "$1"; shift; for a in "$@"; do printf '|%s' "$a"; done; echo; } >> '\(log.path)'
            tail -1 '\(log.path)' | grep -q '^\(failingOn ?? "jamais")' || exit 0
            echo '** Error: refusé par le faux outil'; exit \(status)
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

    // MARK: - Exécution directe, puis invite administrateur

    /// Remplace l'invite : exécute le script sans privilège et garde une trace des demandes.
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
        try await executor.execute([tool.command("-un", "Wi-Fi"), tool.command("-deux")], rollback: [])
        XCTAssertEqual(tool.calls, ["-un|Wi-Fi", "-deux"])
        XCTAssertEqual(prompt.scripts, [])
    }

    func testFailureRollsBackAndReportsTheOriginalErrorWithoutPrompt() async throws {
        let tool = try FakeTool(failingOn: "-deux")
        await XCTAssertThrowsErrorAsync(try await executor.execute(
            [tool.command("-un"), tool.command("-deux"), tool.command("-trois")],
            rollback: [tool.command("-retour")])) { error in
            XCTAssertTrue(error.localizedDescription.contains("refusé par le faux outil"), error.localizedDescription)
        }
        XCTAssertEqual(tool.calls, ["-un", "-deux", "-retour"])
        XCTAssertEqual(prompt.scripts, [])
    }

    /// Compte standard, ou option « Exiger un mot de passe d’administrateur » activée.
    /// Le faux outil refuse aussi avec l'invite : l'essai direct et le lot sont tous deux visibles.
    func testRefusalRunsTheWholeBatchWithASinglePrompt() async throws {
        let tool = try FakeTool(failingOn: "-un", status: 14)
        let commands = [tool.command("-un"), tool.command("-deux")]
        let rollback = [tool.command("-retour")]
        await XCTAssertThrowsErrorAsync(try await executor.execute(commands, rollback: rollback))
        XCTAssertEqual(prompt.scripts, [RealNetworkSetupExecutor.script(commands, rollback: rollback)])
        XCTAssertEqual(tool.calls, ["-un", "-un", "-retour"])
    }

    /// Après une première modification, un refus est un échec : le lot n'est pas rejoué.
    func testLateRefusalRollsBackInsteadOfPrompting() async throws {
        let tool = try FakeTool(failingOn: "-deux", status: 14)
        await XCTAssertThrowsErrorAsync(try await executor.execute(
            [tool.command("-un"), tool.command("-deux")], rollback: [tool.command("-retour")]))
        XCTAssertEqual(tool.calls, ["-un", "-deux", "-retour"])
        XCTAssertEqual(prompt.scripts, [])
    }

    /// Relancer mDNSResponder exige root dans tous les cas : inutile d'essayer sans.
    func testCommandsThatNeedRootGoStraightToThePrompt() async throws {
        let tool = try FakeTool()
        let command = PrivilegedCommand(executable: tool.path, arguments: ["-un"], needsRoot: true)
        try await executor.execute([command], rollback: [])
        XCTAssertEqual(prompt.scripts.count, 1)
        XCTAssertEqual(tool.calls, ["-un"])
        XCTAssertTrue(PrivilegedCommand.flushDNS.contains { $0.needsRoot })
    }

    /// Service installé : il prend le relais de l'invite, pour le lot entier.
    func testServiceReplacesThePromptWhenActive() async throws {
        let refused = try FakeTool(failingOn: "-un", status: 14), accepted = try FakeTool()
        var executor = executor
        executor.service = .fixed(.active)
        executor.service.run = { try await ProcessRunner.run(accepted.path, $0.arguments) }
        try await executor.execute([refused.command("-un"), refused.command("-deux")], rollback: [])
        XCTAssertEqual(refused.calls, ["-un"])
        XCTAssertEqual(accepted.calls, ["-un", "-deux"])
        XCTAssertEqual(prompt.scripts, [])
    }

    func testPromptRemainsWhenTheServiceCannotBeUsed() async throws {
        let tool = try FakeTool()
        let command = PrivilegedCommand(executable: tool.path, arguments: ["-un"], needsRoot: true)
        for (index, status) in [PrivilegedServiceStatus.unsupported, .notInstalled, .outdated, .blocked].enumerated() {
            var executor = executor
            executor.service = .fixed(status)
            try await executor.execute([command], rollback: [])
            XCTAssertEqual(prompt.scripts.count, index + 1, "\(status)")
        }
    }

    func testControlCharactersAreRefusedBeforeRunning() async throws {
        let tool = try FakeTool()
        await XCTAssertThrowsErrorAsync(try await executor.execute([tool.command("-un", "a\nb")], rollback: []))
        XCTAssertEqual(tool.calls, [])
        XCTAssertEqual(prompt.scripts, [])
    }

    /// Vrai outil, service inexistant : aucun réglage ne peut changer.
    /// Selon le compte, macOS refuse l'accès (code attendu) ou le nom du service.
    func testRealToolReportsARefusalWithTheExpectedStatus() async throws {
        let output = try await ProcessRunner.run(
            "/usr/sbin/networksetup", ["-setdnsservers", "Reso-Service-Inexistant", "192.0.2.1"])
        XCTAssertFalse(output.succeeded)
        XCTAssertEqual(
            output.status == RealNetworkSetupExecutor.refusedStatus,
            output.message.contains("requires admin privileges"), output.message)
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
