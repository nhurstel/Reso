import XCTest
@testable import Reso

final class AppEnvironmentTests: XCTestCase {

    /// The host app must never open the real profiles during tests.
    func testDetectsXcodeTestHostBeforeXCTestIsLoaded() {
        XCTAssertTrue(AppEnvironment.detectsTests(environment: ["XCTestConfigurationFilePath": ""]))
        XCTAssertTrue(AppEnvironment.detectsTests(environment: ["XCTestSessionIdentifier": "abc"]))
    }

    func testNormalLaunchIsNotATestRun() {
        XCTAssertFalse(AppEnvironment.detectsTests(environment: ["HOME": "/Users/test", "PATH": "/usr/bin"]))
    }

    // MARK: - Language

    /// A partial translation would mix two languages on screen.
    /// To check this case: xcodebuild test … -testLanguage fr
    func testAppAndSparkleUseTheSameLanguage() throws {
        let sparkle = try XCTUnwrap(Bundle(identifier: "org.sparkle-project.Sparkle"))
        XCTAssertEqual(sparkle.preferredLocalizations.first, Bundle.main.preferredLocalizations.first)
        XCTAssertEqual(Bundle.main.developmentLocalization, "en")
    }

    private func translations(_ language: String) throws -> [String: Any] {
        let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"))
        return ["strings", "stringsdict"].reduce(into: [:]) { all, type in
            let file = NSDictionary(contentsOfFile: "\(path)/Localizable.\(type)") as? [String: Any]
            all.merge(file ?? [:]) { first, _ in first }
        }
    }

    func testFrenchIsComplete() throws {
        let french = try translations("fr")
        XCTAssertGreaterThan(french.count, 500)
        XCTAssertEqual(Set(try translations("en").keys).subtracting(french.keys), [])
        XCTAssertEqual(french["Save Profile"] as? String, "Enregistrer le profil")
    }

    func testPlural() {
        XCTAssertEqual(String(localized: "\(1) profiles deleted"), "1 profile deleted")
        XCTAssertEqual(String(localized: "\(3) profiles deleted"), "3 profiles deleted")
    }

    func testLanguageSettingOnlyReadsThePreferencesOfTheApp() throws {
        let name = "ResoTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(AppLanguage.saved(in: defaults, domain: name), .automatic, "the languages of macOS do not count")
        AppLanguage.french.save(in: defaults)
        XCTAssertEqual(AppLanguage.saved(in: defaults, domain: name), .french)
        AppLanguage.automatic.save(in: defaults)
        XCTAssertEqual(AppLanguage.saved(in: defaults, domain: name), .automatic)
        defaults.set(["fr-CA", "en"], forKey: AppLanguage.key)
        XCTAssertEqual(AppLanguage.saved(in: defaults, domain: name), .french, "chosen in System Settings")
    }

    /// The real script, with a process that ends and a fake `open`.
    func testRelaunchWaitsForTheProcessToEnd() async throws {
        let script = AppRelauncher.script.replacingOccurrences(of: "/usr/bin/open", with: "/bin/echo")
        let output = try await ProcessRunner.run(
            "/bin/sh", ["-c", "/bin/sleep 0.4 & pid=$!; /bin/sh -c \"$1\" sh $pid Reso.app", "sh", script])
        XCTAssertEqual(output.stdout, "Reso.app\n")
    }

    // MARK: - Menu bar icon

    private func withDefaults(_ body: (UserDefaults) -> Void) {
        let name = "ResoTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else { return XCTFail("suite unavailable") }
        defer { defaults.removePersistentDomain(forName: name) }
        body(defaults)
    }

    /// New installation: the preference does not exist yet, the icon must stay visible.
    func testMenuBarIconIsShownWhenNeverConfigured() {
        withDefaults { XCTAssertTrue(AppSettings.isMenuBarEnabled(in: $0)) }
    }

    func testMenuBarIconFollowsUserChoice() {
        withDefaults { defaults in
            defaults.set(false, forKey: AppSettings.menuBarEnabledKey)
            XCTAssertFalse(AppSettings.isMenuBarEnabled(in: defaults))
            defaults.set(true, forKey: AppSettings.menuBarEnabledKey)
            XCTAssertTrue(AppSettings.isMenuBarEnabled(in: defaults))
        }
    }
}
