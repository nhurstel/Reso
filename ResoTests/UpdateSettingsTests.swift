import XCTest

// MARK: - Update settings

final class UpdateSettingsTests: XCTestCase {

    /// Without these keys, Sparkle opens the archive before checking it, and trusts any feed.
    func testFeedAndArchiveMustBeSigned() {
        for key in ["SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed", "SURequireFeedBundleIdentifier"] {
            XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: key) as? Bool, true, key)
        }
        XCTAssertNotNil(Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey"))
        XCTAssertEqual(
            Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String, "https://nhurstel.github.io/Reso/appcast.xml")
    }
}
