import Foundation
import OSLog

// MARK: - ResoLogger
// Un point d'entrée par catégorie : `ResoLogger.apply.info("…")`.
// Visible dans Console.app (sous-système « com.reso.app ») et dans la console intégrée.

enum ResoLogger {
    static let network    = ResoLog("network")
    static let profiles   = ResoLog("profiles")
    static let apply      = ResoLog("apply")
    static let autoswitch = ResoLog("autoswitch")
    static let diagnostic = ResoLog("diagnostic")
    static let privilege  = ResoLog("privilege")
    static let scanner    = ResoLog("scanner")
    static let ui         = ResoLog("ui")
}

// MARK: - ResoLog

struct ResoLog: Sendable {
    let category: String
    private let logger: Logger

    init(_ category: String) {
        self.category = category
        logger = Logger(subsystem: "com.reso.app", category: category)
    }

    func debug(_ message: String) { write(.debug, message) }
    func info(_ message: String) { write(.info, message) }
    func warning(_ message: String) { write(.warning, message) }
    func error(_ message: String) { write(.error, message) }

    private func write(_ level: DebugConsoleService.LogLevel, _ message: String) {
        // Les messages contiennent des SSID et des adresses : ils restent privés dans le
        // journal système (comportement par défaut d'OSLog pour une valeur dynamique).
        switch level {
        case .debug:   logger.debug("\(message)")
        case .info:    logger.info("\(message)")
        case .warning: logger.warning("\(message)")
        case .error:   logger.error("\(message)")
        }
        let date = Date()
        DispatchQueue.main.async {
            DebugConsoleService.shared.log(message, category: category, level: level, date: date)
        }
    }
}
