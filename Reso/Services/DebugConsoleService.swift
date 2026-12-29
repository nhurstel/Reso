import SwiftUI

// MARK: - DebugConsoleService
// Service de capture des logs en temps réel pour la console debug intégrée.

@MainActor
final class DebugConsoleService: ObservableObject {

    /// Instance unique : les messages émis avant l'ouverture de la fenêtre sont conservés.
    static let shared = DebugConsoleService()

    // MARK: - LogEntry

    struct LogEntry: Identifiable {
        let id = UUID()
        let timestamp: Date
        let category: String
        let level: LogLevel
        let message: String
    }

    // MARK: - LogLevel

    enum LogLevel: String, CaseIterable, Identifiable {
        case debug   = "debug"
        case info    = "info"
        case warning = "warning"
        case error   = "error"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .debug:   return "Débogage"
            case .info:    return "Information"
            case .warning: return "Alerte"
            case .error:   return "Erreur"
            }
        }

    }

    // MARK: - State

    @Published var entries: [LogEntry] = []
    @Published var filterCategory: String? = nil
    @Published var filterLevel: LogLevel? = nil

    let maxEntries = 500

    // MARK: - Categories

    var availableCategories: [String] {
        Array(Set(entries.map { $0.category })).sorted()
    }

    // MARK: - Filtered

    var filteredEntries: [LogEntry] {
        entries.filter { entry in
            if let cat = filterCategory, entry.category != cat { return false }
            if let lvl = filterLevel, entry.level != lvl { return false }
            return true
        }
    }

    // MARK: - Actions

    func log(_ message: String, category: String, level: LogLevel = .info, date: Date = Date()) {
        let entry = LogEntry(
            timestamp: date,
            category: category,
            level: level,
            message: message
        )
        entries.append(entry)

        // Limiter le nombre d'entrées
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
    }

    func clear() {
        entries.removeAll()
    }
}
