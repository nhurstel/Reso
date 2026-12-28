import Foundation

// MARK: - AppEnvironment

enum AppEnvironment {
    /// Vrai quand l'app sert d'hôte aux tests unitaires.
    static let isRunningTests = detectsTests(environment: ProcessInfo.processInfo.environment)
        || NSClassFromString("XCTestCase") != nil

    /// Xcode renseigne ces variables avant de lancer l'app hôte, alors que la classe
    /// `XCTestCase` peut n'être chargée qu'après la création des services.
    static func detectsTests(environment: [String: String]) -> Bool {
        environment.keys.contains { $0.hasPrefix("XCTest") }
    }
}
