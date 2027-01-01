import XCTest
@testable import Reso

// MARK: - Commands accepted by the service

final class PrivilegedServiceCommandTests: XCTestCase {

    func testEverythingResoAppliesIsAllowed() throws {
        for profile in [NetworkProfile.testDHCP(), .testStaticIP(), .testProxyPAC()] {
            for command in try NetworkCommandPlanner.commands(for: profile, service: "Wi-Fi") {
                XCTAssertTrue(command.isAllowedInService, command.logDescription)
            }
        }
        XCTAssertTrue(PrivilegedCommand.flushDNS.allSatisfy(\.isAllowedInService))
    }

    func testEverythingElseIsRefused() {
        for command in [
            PrivilegedCommand(executable: "/bin/sh", arguments: ["-setdhcp"]),
            PrivilegedCommand(executable: "/tmp/networksetup", arguments: ["-setdhcp", "Wi-Fi"]),
            PrivilegedCommand(executable: "/usr/bin/killall", arguments: ["-HUP", "Finder"]),
            PrivilegedCommand(executable: "/usr/bin/killall", arguments: ["-9", "mDNSResponder"]),
            PrivilegedCommand(executable: "/usr/sbin/networksetup", arguments: []),
            .networksetup("-setnetworkserviceenabled", ["Wi-Fi", "off"]),
            .networksetup("-setdnsservers", ["Wi-Fi", "1.1.1.1\n-x"]),
        ] {
            XCTAssertFalse(command.isAllowedInService, "\(command)")
        }
    }

    func testOnlyAnExactFingerprintMakesARequirement() {
        let hash = String(repeating: "a1", count: 20)
        XCTAssertEqual(PrivilegedServiceContract.requirement(hash: hash), "cdhash H\"\(hash)\"")
        for bad in ["", "a1", hash + "a1", String(repeating: "\"", count: 40), String(repeating: "z", count: 40)] {
            XCTAssertNil(PrivilegedServiceContract.requirement(hash: bad), bad)
        }
    }
}

// MARK: - Real exchange between the app and the service, in the same process

final class PrivilegedServiceConnectionTests: XCTestCase {

    /// `delegate` is a weak reference: the handler is kept until the end of the test.
    private var running: [(listener: NSXPCListener, handler: PrivilegedServiceHandler)] = []

    override func tearDown() {
        running.forEach { $0.listener.invalidate() }
        running = []
    }

    private func connection(uid: uid_t = getuid(), requirement: String? = nil) -> PrivilegedServiceConnection {
        let handler = PrivilegedServiceHandler(uid: uid)
        let listener = NSXPCListener.anonymous()
        listener.delegate = handler
        if let requirement { listener.setConnectionCodeSigningRequirement(requirement) }
        listener.activate()
        running.append((listener, handler))
        let endpoint = listener.endpoint
        return PrivilegedServiceConnection { NSXPCConnection(listenerEndpoint: endpoint) }
    }

    func testAnswersTheAuthorizedAccount() async {
        let answered = await connection().ping()
        XCTAssertTrue(answered)
    }

    func testIgnoresAnotherAccount() async {
        let answered = await connection(uid: getuid() + 1).ping()
        XCTAssertFalse(answered)
    }

    func testIgnoresAnotherApp() async throws {
        let requirement = try XCTUnwrap(PrivilegedServiceContract.requirement(hash: String(repeating: "0", count: 40)))
        let answered = await connection(requirement: requirement).ping()
        XCTAssertFalse(answered)
    }

    func testRefusesACommandOutsideTheList() async throws {
        let output = try await connection().run(PrivilegedCommand(executable: "/usr/bin/true", arguments: []))
        XCTAssertEqual(output.status, EX_NOPERM)
        XCTAssertTrue(output.message.contains("rejected"), output.message)
    }

    /// Nonexistent network service: `networksetup` really runs, without being able to change anything.
    func testReturnsTheToolStatusAndMessage() async throws {
        let output = try await connection().run(.networksetup("-setdnsservers", ["Reso-Nonexistent-Service", "192.0.2.1"]))
        XCTAssertFalse(output.succeeded)
        XCTAssertNotEqual(output.status, EX_NOPERM)
        XCTAssertFalse(output.message.isEmpty)
    }
}

// MARK: - App identity

final class AppIdentityTests: XCTestCase {

    private let info: [String: Any] = [
        "LibraryConstraints": Data([1]),
        kSecCodeInfoFlags as String: NSNumber(value: 0x10002),
        kSecCodeInfoUnique as String: Data(repeating: 0xa1, count: 20),
    ]

    func testProtectedAppHasAnIdentity() {
        XCTAssertEqual(AppIdentity.hash(from: info), String(repeating: "a1", count: 20))
    }

    /// Each of these omissions would let another app take the place of Reso.
    func testUnprotectedAppHasNone() {
        var unlocked = info, soft = info, debuggable = info
        unlocked["LibraryConstraints"] = nil
        soft[kSecCodeInfoFlags as String] = NSNumber(value: 0x2)
        debuggable[kSecCodeInfoEntitlementsDict as String] = ["com.apple.security.get-task-allow": true]
        for weak in [unlocked, soft, debuggable] { XCTAssertNil(AppIdentity.hash(from: weak)) }
    }

    /// Without this entitlement, the app quits at launch on any Mac with SIP enabled.
    func testAppMayLoadSparkleWithoutACertificate() throws {
        var code: SecStaticCode?
        XCTAssertEqual(SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code), errSecSuccess)
        let info = try XCTUnwrap(AppIdentity.information(of: XCTUnwrap(code)))
        let entitlements = info[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        XCTAssertEqual(entitlements?["com.apple.security.cs.disable-library-validation"] as? Bool, true)
    }

    func testDevelopmentBuildIsNeverAuthorized() {
        XCTAssertNil(AppIdentity.current)
    }
}

// MARK: - Installing
// The script really runs, without privileges, in a temporary folder and with a fake launchctl.

final class PrivilegedServiceInstallerTests: XCTestCase {

    private let identity = String(repeating: "a1", count: 20)
    private var root = URL(fileURLWithPath: "/")
    private var locations = PrivilegedServiceInstaller.Locations()

    override func setUpWithError() throws {
        root = StorageLocation.ephemeral().directory
        let daemons = root.appendingPathComponent("daemons")
        try FileManager.default.createDirectory(at: daemons, withIntermediateDirectories: true)
        let launchctl = root.appendingPathComponent("launchctl")
        try "#!/bin/sh\necho \"$1\" >> '\(root.path)/log'\n[ \"$1\" != print ]\n"
            .write(to: launchctl, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launchctl.path)
        try "rule".write(to: root.appendingPathComponent("legacy"), atomically: true, encoding: .utf8)
        locations = PrivilegedServiceInstaller.Locations(
            tools: root.appendingPathComponent("tools").path, daemons: daemons.path,
            legacyRule: root.appendingPathComponent("legacy").path, launchctl: launchctl.path,
            owner: "\(getuid()):\(getgid())")
    }

    /// The real service, as shipped in the app. It is copied, never launched.
    private let tool = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/ResoService")
    private var app: URL { root.appendingPathComponent("L'app.app") }
    private var appTool: URL { app.appendingPathComponent("Contents/MacOS/ResoService") }

    /// Small app signed like Reso, universal like it, with the service inside. Returns its hash.
    private func makeApp() async throws -> String {
        try FileManager.default.createDirectory(at: appTool.deletingLastPathComponent(), withIntermediateDirectories: true)
        let info = ["CFBundleExecutable": "Reso", "CFBundleIdentifier": "com.reso.sample", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        try await makeUniversal(appTool, arm: tool)
        try await makeUniversal(app.appendingPathComponent("Contents/MacOS/Reso"), arm: tool)
        try await sign(app)
        return try fingerprint(app)
    }

    /// Each architecture has its own hash.
    private func makeUniversal(_ url: URL, arm: URL, intelIdentifier: String = "intel") async throws {
        let intel = root.appendingPathComponent("intel")
        try await run("/usr/bin/lipo", "/usr/bin/true", "-thin", "x86_64", "-output", intel.path)
        try await run("/usr/bin/codesign", "--force", "--sign", "-", "--identifier", intelIdentifier, intel.path)
        try? FileManager.default.removeItem(at: url)
        try await run("/usr/bin/lipo", "-create", arm.path, intel.path, "-output", url.path)
    }

    private func fingerprint(_ url: URL) throws -> String {
        var code: SecStaticCode?
        XCTAssertEqual(SecStaticCodeCreateWithPath(url as CFURL, [], &code), errSecSuccess)
        let signature = try XCTUnwrap(AppIdentity.information(of: XCTUnwrap(code)))
        let hash = try XCTUnwrap(signature[kSecCodeInfoUnique as String] as? Data)
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    private func sign(_ url: URL) async throws {
        try await run("/usr/bin/codesign", "--force", "--sign", "-", url.path)
    }

    private func run(_ executable: String, _ arguments: String...) async throws {
        let output = try await ProcessRunner.run(executable, arguments)
        XCTAssertTrue(output.succeeded, output.message)
    }

    private func install(hash: String) async throws -> ProcessOutput {
        let daemon = try PrivilegedServiceInstaller.daemonDefinition(uid: getuid(), identity: identity, locations: locations)
        let script = PrivilegedServiceInstaller.installScript(
            app: app.path, requirement: try XCTUnwrap(PrivilegedServiceContract.requirement(hash: hash)),
            daemon: daemon, locations: locations)
        return try await ProcessRunner.run("/bin/sh", ["-c", script])
    }

    private func assertRefused(_ output: ProcessOutput, line: UInt = #line) throws {
        XCTAssertFalse(output.succeeded, line: line)
        XCTAssertTrue(output.message.contains("modified"), output.message, line: line)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: locations.tools), [], line: line)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: locations.daemons), [], line: line)
        XCTAssertTrue(FileManager.default.fileExists(atPath: locations.legacyRule), line: line)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("log").path), line: line)
    }

    private func status(uid: uid_t = getuid(), identity: String?, responds: Bool = true) async -> PrivilegedServiceStatus {
        await PrivilegedServiceInstaller.resolveStatus(
            identity: identity, uid: uid, locations: locations, responds: { responds })
    }

    func testInstallThenUninstall() async throws {
        let absent = await status(identity: identity)
        XCTAssertEqual(absent, .notInstalled)

        let output = try await install(hash: makeApp())
        XCTAssertTrue(output.succeeded, output.message)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: locations.tool)), try Data(contentsOf: tool))
        let modes = try [locations.tool, locations.daemon].map {
            try FileManager.default.attributesOfItem(atPath: $0)[.posixPermissions] as? Int
        }
        XCTAssertEqual(modes, [0o755, 0o644])
        XCTAssertFalse(FileManager.default.fileExists(atPath: locations.legacyRule), "The old sudoers rule goes away too")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: locations.tools), ["ResoService"])
        let log = try String(contentsOf: root.appendingPathComponent("log"), encoding: .utf8)
        XCTAssertEqual(log.split(separator: "\n"), ["bootout", "print", "enable", "bootstrap"])

        let active = await status(identity: identity)
        XCTAssertEqual(active, .active)
        let blocked = await status(identity: identity, responds: false)
        XCTAssertEqual(blocked, .blocked)
        let otherVersion = await status(identity: String(repeating: "b2", count: 20))
        XCTAssertEqual(otherVersion, .outdated)
        let otherAccount = await status(uid: getuid() + 1, identity: identity)
        XCTAssertEqual(otherAccount, .outdated)
        let unprotected = await status(identity: nil)
        XCTAssertEqual(unprotected, .unsupported)

        let removal = try await ProcessRunner.run(
            "/bin/sh", ["-c", PrivilegedServiceInstaller.uninstallScript(locations: locations)])
        XCTAssertTrue(removal.succeeded, removal.message)
        XCTAssertFalse(FileManager.default.fileExists(atPath: locations.tool))
        XCTAssertFalse(FileManager.default.fileExists(atPath: locations.daemon))
    }

    /// With SIP enabled, Gatekeeper takes a file with the extension of a bundle (".service", ".app")
    /// for a bundle, fails to protect it, and kills it at each launch.
    func testToolNameHasNoExtension() {
        XCTAssertEqual(URL(fileURLWithPath: PrivilegedServiceInstaller.Locations().tool).pathExtension, "")
    }

    /// Up to Beta 1.8, the tool was named com.reso.service.
    func testToolOfEarlierVersionsGoesAway() async throws {
        let former = URL(fileURLWithPath: locations.tools).appendingPathComponent("com.reso.service")
        func plant() throws {
            try FileManager.default.createDirectory(atPath: locations.tools, withIntermediateDirectories: true)
            try Data("former".utf8).write(to: former)
        }
        try plant()
        let installation = try await install(hash: makeApp())
        XCTAssertTrue(installation.succeeded, installation.message)
        XCTAssertFalse(FileManager.default.fileExists(atPath: former.path), "after an installation")

        try plant()
        let removal = try await ProcessRunner.run(
            "/bin/sh", ["-c", PrivilegedServiceInstaller.uninstallScript(locations: locations)])
        XCTAssertTrue(removal.succeeded, removal.message)
        XCTAssertFalse(FileManager.default.fileExists(atPath: former.path), "after a removal")
    }

    /// An executable replaced in the app must never run as root, even correctly signed.
    func testReplacedToolIsRefused() async throws {
        let hash = try await makeApp()
        try FileManager.default.removeItem(at: appTool)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: appTool)
        try await sign(appTool)
        try assertRefused(await install(hash: hash))
        // The whole app signed again is consistent, but it is no longer the one that is open.
        try await sign(app)
        try assertRefused(await install(hash: hash))
    }

    /// The Intel slice of the service is not verified: it must therefore never be installed.
    func testOtherArchitectureIsNeverInstalled() async throws {
        let hash = try await makeApp()
        try await makeUniversal(appTool, arm: tool, intelIdentifier: "other")
        let output = try await install(hash: hash)
        guard output.succeeded else { return try assertRefused(output) }
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: locations.tool)), try Data(contentsOf: tool))
    }

    /// A link would make root read a file that the account can still change.
    func testLinkedToolIsRefused() async throws {
        let hash = try await makeApp()
        let outside = root.appendingPathComponent("outside")
        try FileManager.default.moveItem(at: appTool, to: outside)
        try FileManager.default.createSymbolicLink(at: appTool, withDestinationURL: outside)
        try assertRefused(await install(hash: hash))
    }

    func testScriptSurvivesAppleScriptQuoting() async throws {
        let daemon = try PrivilegedServiceInstaller.daemonDefinition(uid: 501, identity: identity, locations: .init())
        let script = PrivilegedServiceInstaller.installScript(app: "/Apps/L'été/Reso.app", requirement: "cdhash H\"\(identity)\"", daemon: daemon)
        let output = try await ProcessRunner.run(
            "/usr/bin/osascript", ["-e", "return \"\(ShellQuoting.appleScript(script))\""])
        XCTAssertEqual(output.stdout.trimmingCharacters(in: .newlines), script)
    }
}

// MARK: - Choice of the user

@MainActor
final class PasswordViewModelTests: XCTestCase {

    private final class FakeSystem: @unchecked Sendable {
        var status = PrivilegedServiceStatus.notInstalled
        var installError: Error?
        var client: PrivilegedService {
            var client = PrivilegedService.fixed(.notInstalled)
            client.status = { self.status }
            client.install = {
                if let error = self.installError { throw error }
                self.status = .active
            }
            client.uninstall = { self.status = .notInstalled }
            return client
        }
    }

    func testInstallThenUninstall() async {
        let vm = PasswordViewModel(service: FakeSystem().client, checkRequirement: { true })
        await vm.refresh()
        XCTAssertEqual(vm.status, .notInstalled)
        XCTAssertTrue(vm.isPasswordRequired)
        await vm.install()
        XCTAssertEqual(vm.status, .active)
        await vm.uninstall()
        XCTAssertEqual(vm.status, .notInstalled)
    }

    func testCancelledPromptIsNotAnError() async {
        let system = FakeSystem()
        system.installError = AppError.privilegeRequired
        let vm = PasswordViewModel(service: system.client, checkRequirement: { false })
        await vm.install()
        XCTAssertNil(vm.errorMessage)

        system.installError = AppError.authorizationError("refus")
        await vm.install()
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertFalse(vm.isWorking)
    }
}
