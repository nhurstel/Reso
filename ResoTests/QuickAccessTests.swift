import XCTest
@testable import Reso

// MARK: - Règles

final class QuickAccessRulesTests: XCTestCase {

    private func covers(_ profile: NetworkProfile, includesProxy: Bool = false) throws -> Bool {
        try NetworkCommandPlanner.commands(for: profile, service: "Wi-Fi")
            .allSatisfy { QuickAccessRules.covers($0, includesProxy: includesProxy) }
    }

    func testAddressAndDNSProfilesNeedNoPassword() throws {
        XCTAssertTrue(try covers(.testDHCP()))
        XCTAssertTrue(try covers(.testStaticIP()))
        XCTAssertTrue(PrivilegedCommand.flushDNS.allSatisfy { QuickAccessRules.covers($0, includesProxy: false) })
    }

    /// Rediriger tout le trafic web sans mot de passe est le plus risqué : c'est un choix explicite.
    func testProxiesRequireTheOption() throws {
        XCTAssertFalse(try covers(.testProxyPAC()))
        XCTAssertTrue(try covers(.testProxyPAC(), includesProxy: true))
    }

    func testOtherCommandsAreNeverCovered() {
        for command in [
            PrivilegedCommand.networksetup("-setnetworkserviceenabled", ["Wi-Fi", "off"]),
            PrivilegedCommand(executable: "/bin/sh", arguments: ["-setdhcp"]),
            PrivilegedCommand(executable: "/usr/bin/killall", arguments: ["-HUP", "Finder"]),
            .networksetup("-setwebproxystate", ["Wi-Fi", "on"]),
        ] {
            XCTAssertFalse(QuickAccessRules.covers(command, includesProxy: false), "\(command)")
        }
    }

    /// Validées par le vrai `visudo`, en lecture seule sur un fichier temporaire.
    func testRulesAreValidSudoersSyntax() async throws {
        for includesProxy in [false, true] {
            let file = StorageLocation.ephemeral().directory.appendingPathComponent("rules")
            let lines = QuickAccessRules.lines(uid: 501, includesProxy: includesProxy)
            try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            let output = try await ProcessRunner.run("/usr/sbin/visudo", ["-cf", file.path])
            XCTAssertTrue(output.succeeded, output.message)
            XCTAssertEqual(lines.contains { $0.contains("-setautoproxyurl") }, includesProxy)
        }
    }
}

// MARK: - État

final class QuickAccessStatusTests: XCTestCase {

    private func status(file: Bool, version: Int, sudo: Bool, proxy: Bool = false) async -> QuickAccessStatus {
        await QuickAccessInstaller.resolveStatus(
            fileExists: file, installedVersion: version, includesProxy: proxy, sudoWorks: { sudo })
    }

    func testStatusReflectsTheSystem() async {
        let absent = await status(file: false, version: QuickAccessRules.version, sudo: true)
        XCTAssertEqual(absent, .notInstalled, "Compte administrateur sans règle : sudo -n peut répondre oui")
        let legacy = await status(file: true, version: 0, sudo: true)
        XCTAssertEqual(legacy, .outdated, "Ancienne règle, trop large")
        let broken = await status(file: true, version: QuickAccessRules.version, sudo: false)
        XCTAssertEqual(broken, .outdated)
        let active = await status(file: true, version: QuickAccessRules.version, sudo: true, proxy: true)
        XCTAssertEqual(active, .active(includesProxy: true))
    }
}

// MARK: - Installation
// Le script est exécuté réellement, sans privilège, dans un dossier temporaire.

final class QuickAccessInstallScriptTests: XCTestCase {

    private func install(_ lines: [String], in directory: URL) async throws -> ProcessOutput {
        let script = QuickAccessInstaller.installScript(
            lines: lines, directory: directory.path, owner: "\(getuid()):\(getgid())")
        return try await ProcessRunner.run("/bin/sh", ["-c", script])
    }

    func testInstallsReadOnlyFileWithExactRules() async throws {
        let directory = StorageLocation.ephemeral().directory
        let lines = QuickAccessRules.lines(uid: getuid(), includesProxy: true)
        let output = try await install(lines, in: directory)
        XCTAssertTrue(output.succeeded, output.message)

        let file = directory.appendingPathComponent("reso")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), lines.joined(separator: "\n") + "\n")
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o440)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["reso"])
    }

    /// Un fichier sudoers invalide peut bloquer `sudo` sur toute la machine.
    func testInvalidRulesLeaveTheExistingFileUntouched() async throws {
        let directory = StorageLocation.ephemeral().directory
        let file = directory.appendingPathComponent("reso")
        try "existant".write(to: file, atomically: true, encoding: .utf8)

        let output = try await install(["ceci n'est pas une règle ("], in: directory)
        XCTAssertFalse(output.succeeded)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "existant")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["reso"])
    }

    func testScriptSurvivesAppleScriptQuoting() async throws {
        let script = QuickAccessInstaller.installScript(lines: QuickAccessRules.lines(uid: 501, includesProxy: true))
        let output = try await ProcessRunner.run(
            "/usr/bin/osascript", ["-e", "return \"\(ShellQuoting.appleScript(script))\""])
        XCTAssertEqual(output.stdout.trimmingCharacters(in: .newlines), script)
    }
}

// MARK: - PrivilegeViewModel

@MainActor
final class PrivilegeViewModelTests: XCTestCase {

    private final class FakeSystem: @unchecked Sendable {
        var status = QuickAccessStatus.notInstalled
        var installError: Error?
        var client: QuickAccess {
            QuickAccess(
                status: { self.status },
                install: { proxy in
                    if let error = self.installError { throw error }
                    self.status = .active(includesProxy: proxy)
                },
                uninstall: { self.status = .notInstalled })
        }
    }

    private func makeDefaults() -> UserDefaults {
        let suite = "com.reso.test.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite) ?? .standard
    }

    func testBannerIsProposedThenHiddenAfterInstall() async {
        let system = FakeSystem()
        let vm = PrivilegeViewModel(quickAccess: system.client, defaults: makeDefaults())
        await vm.refresh()
        XCTAssertTrue(vm.showsBanner)

        await vm.install(includesProxy: false)
        XCTAssertEqual(vm.status, .active(includesProxy: false))
        XCTAssertFalse(vm.showsBanner)
        XCTAssertNil(vm.errorMessage)
    }

    func testUninstallIsReflected() async {
        let system = FakeSystem()
        system.status = .active(includesProxy: false)
        let vm = PrivilegeViewModel(quickAccess: system.client, defaults: makeDefaults())
        await vm.refresh()
        await vm.uninstall()
        XCTAssertEqual(vm.status, .notInstalled)
    }

    func testDismissedBannerStaysHiddenAfterRelaunch() async {
        let system = FakeSystem(), defaults = makeDefaults()
        let vm = PrivilegeViewModel(quickAccess: system.client, defaults: defaults)
        await vm.refresh()
        vm.dismissBanner()
        XCTAssertFalse(vm.showsBanner)

        let relaunched = PrivilegeViewModel(quickAccess: system.client, defaults: defaults)
        await relaunched.refresh()
        XCTAssertFalse(relaunched.showsBanner)
    }

    /// Une ancienne règle trop large est un problème de sécurité : on le rappelle.
    func testOutdatedRuleIsShownEvenIfTheBannerWasDismissed() async {
        let system = FakeSystem(), defaults = makeDefaults()
        let vm = PrivilegeViewModel(quickAccess: system.client, defaults: defaults)
        await vm.refresh()
        vm.dismissBanner()
        system.status = .outdated
        await vm.refresh()
        XCTAssertTrue(vm.showsBanner)
    }

    func testCancelledPromptIsNotAnError() async {
        let system = FakeSystem()
        system.installError = AppError.privilegeRequired
        let vm = PrivilegeViewModel(quickAccess: system.client, defaults: makeDefaults())
        await vm.install(includesProxy: false)
        XCTAssertNil(vm.errorMessage)

        system.installError = AppError.sudoersError("refus")
        await vm.install(includesProxy: false)
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertFalse(vm.isWorking)
    }
}
