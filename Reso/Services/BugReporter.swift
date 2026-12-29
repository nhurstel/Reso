import AppKit
import Foundation
import UniformTypeIdentifiers

// MARK: - BugReporter
// Bug report : informations système et derniers messages du journal, dans un fichier .log.
// Aucun envoi réseau.

enum BugReporter {

    // MARK: - Contenu

    /// Les 150 derniers messages : la taille du fichier reste limitée.
    static let maxEntries = 150

    static func generateReport(logs: [DebugConsoleService.LogEntry], date: Date = Date()) -> String {
        let entries = logs.suffix(maxEntries)
        let header = [
            "Bug report de Reso",
            "Date : \(Measure.fileTimestamp(date))",
            "macOS : \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Modèle : \(machineModel())",
            "Version : \(appVersion())",
            "Messages : \(entries.count) sur \(logs.count)",
            "",
        ]
        return (header + entries.map { entry in
            "\(Measure.fileTimestamp(entry.timestamp)) \(entry.level.title) [\(entry.category)] \(entry.message)"
        }).joined(separator: "\n")
    }

    static func fileName(date: Date = Date()) -> String { "\(Measure.fileDate(date))-reso-rapport.log" }

    // MARK: - Export

    /// - Returns: `false` si l'utilisateur a annulé.
    @MainActor
    static func export(logs: [DebugConsoleService.LogEntry]) throws -> Bool {
        let report = generateReport(logs: logs)

        let panel = NSSavePanel()
        panel.title = "Exporter bug report"
        panel.nameFieldStringValue = fileName()
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return false }

        try report.write(to: url, atomically: true, encoding: .utf8)
        ResoLogger.ui.info("Bug report exporté : \(url.lastPathComponent)")
        return true
    }

    // MARK: - Système

    private static func appVersion() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "Reso \(version) (\(build))"
    }

    private static func machineModel() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "inconnu" }
        var model = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &model, &size, nil, 0)
        return String(cString: model)
    }
}
