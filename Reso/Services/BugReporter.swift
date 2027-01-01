import AppKit
import Foundation
import UniformTypeIdentifiers

// MARK: - BugReporter
// Bug report: system information and latest log messages, in a .log file.
// Nothing is sent over the network.

enum BugReporter {

    // MARK: - Content

    /// The latest 150 messages: the file size stays limited.
    static let maxEntries = 150

    static func generateReport(logs: [DebugConsoleService.LogEntry], date: Date = Date()) -> String {
        let entries = logs.suffix(maxEntries)
        let header = [
            "Reso bug report",
            "Date: \(Measure.fileTimestamp(date))",
            "macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Model: \(machineModel())",
            "Version: \(appVersion())",
            "Messages: \(entries.count) of \(logs.count)",
            "",
        ]
        return (header + entries.map { entry in
            "\(Measure.fileTimestamp(entry.timestamp)) \(entry.level.title) [\(entry.category)] \(entry.message)"
        }).joined(separator: "\n")
    }

    static func fileName(date: Date = Date()) -> String { "\(Measure.fileDate(date))-reso-rapport.log" }

    // MARK: - Export

    /// - Returns: `false` if the user cancelled.
    @MainActor
    static func export(logs: [DebugConsoleService.LogEntry]) throws -> Bool {
        let report = generateReport(logs: logs)

        let panel = NSSavePanel()
        panel.title = String(localized: "Bug Report")
        panel.nameFieldStringValue = fileName()
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return false }

        try report.write(to: url, atomically: true, encoding: .utf8)
        ResoLogger.ui.info("Bug report exported: \(url.lastPathComponent)")
        return true
    }

    // MARK: - System

    private static func appVersion() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "Reso \(version) (\(build))"
    }

    private static func machineModel() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "unknown" }
        var model = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &model, &size, nil, 0)
        return String(cString: model)
    }
}
