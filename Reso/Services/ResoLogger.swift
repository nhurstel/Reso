import OSLog

// MARK: - Structured logging via OSLog + Console Debug

enum ResoLogger {
    private static let subsystem = "com.reso.app"

    static let network    = Logger(subsystem: subsystem, category: "network")
    static let profiles   = Logger(subsystem: subsystem, category: "profiles")
    static let apply      = Logger(subsystem: subsystem, category: "apply")
    static let autoswitch = Logger(subsystem: subsystem, category: "autoswitch")
    static let helper     = Logger(subsystem: subsystem, category: "helper")
    static let diagnostic = Logger(subsystem: subsystem, category: "diagnostic")
    static let privilege  = Logger(subsystem: subsystem, category: "privilege")
    static let scanner    = Logger(subsystem: subsystem, category: "scanner")
    static let ui         = Logger(subsystem: subsystem, category: "ui")

    // MARK: - Console Debug bridge

    /// Référence vers le service de console debug (injectée au lancement).
    @MainActor static var console: DebugConsoleService?

    /// Log vers OSLog + console debug.
    @MainActor
    static func log(
        _ logger: Logger,
        category: String,
        level: DebugConsoleService.LogLevel,
        _ message: String
    ) {
        // Log vers OSLog
        switch level {
        case .debug:   logger.debug("\(message)")
        case .info:    logger.info("\(message)")
        case .warning: logger.warning("\(message)")
        case .error:   logger.error("\(message)")
        }

        // Log vers console debug
        console?.log(message, category: category, level: level)
    }

    /// Variante non-MainActor qui dispatche vers le MainActor.
    nonisolated static func logAsync(
        _ logger: Logger,
        category: String,
        level: DebugConsoleService.LogLevel,
        _ message: String
    ) {
        // Log immédiat vers OSLog (thread-safe)
        switch level {
        case .debug:   logger.debug("\(message)")
        case .info:    logger.info("\(message)")
        case .warning: logger.warning("\(message)")
        case .error:   logger.error("\(message)")
        }

        // Log vers console debug via MainActor
        Task { @MainActor in
            console?.log(message, category: category, level: level)
        }
    }
}

// Usage:
//   ResoLogger.log(ResoLogger.apply, category: "apply", level: .info, "Profil appliqué")
//   ResoLogger.network.info("Direct OSLog only")
//
// Visible dans Console.app > filtrer par "com.reso.app"
// + dans la console debug intégrée si activée
