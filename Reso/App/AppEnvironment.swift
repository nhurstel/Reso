import Foundation

// MARK: - AppEnvironment

enum AppEnvironment {
    /// True when the app hosts the unit tests.
    static let isRunningTests = detectsTests(environment: ProcessInfo.processInfo.environment)
        || NSClassFromString("XCTestCase") != nil

    /// Xcode sets these variables before launching the host app, whereas the
    /// `XCTestCase` class may only be loaded after the services are created.
    static func detectsTests(environment: [String: String]) -> Bool {
        environment.keys.contains { $0.hasPrefix("XCTest") }
    }
}
