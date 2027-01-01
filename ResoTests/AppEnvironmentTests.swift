import XCTest
@testable import Reso

final class AppEnvironmentTests: XCTestCase {

    /// L'app hôte ne doit jamais ouvrir les vrais profils pendant les tests.
    func testDetectsXcodeTestHostBeforeXCTestIsLoaded() {
        XCTAssertTrue(AppEnvironment.detectsTests(environment: ["XCTestConfigurationFilePath": ""]))
        XCTAssertTrue(AppEnvironment.detectsTests(environment: ["XCTestSessionIdentifier": "abc"]))
    }

    func testNormalLaunchIsNotATestRun() {
        XCTAssertFalse(AppEnvironment.detectsTests(environment: ["HOME": "/Users/test", "PATH": "/usr/bin"]))
    }

    // MARK: - Langue

    /// Une traduction partielle mélangeait deux langues sur un Mac en anglais.
    /// Pour le vérifier dans ce cas : xcodebuild test … -testLanguage en
    func testAppAndSparkleAreInFrenchWhateverTheSystemLanguage() throws {
        XCTAssertEqual(Bundle.main.preferredLocalizations, ["fr"])
        let sparkle = try XCTUnwrap(Bundle(identifier: "org.sparkle-project.Sparkle"))
        XCTAssertEqual(sparkle.preferredLocalizations, ["fr"])
    }

    // MARK: - Icône de la barre de menus

    private func withDefaults(_ body: (UserDefaults) -> Void) {
        let name = "ResoTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else { return XCTFail("suite indisponible") }
        defer { defaults.removePersistentDomain(forName: name) }
        body(defaults)
    }

    /// Installation neuve : la préférence n'existe pas encore, l'icône doit rester visible.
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
