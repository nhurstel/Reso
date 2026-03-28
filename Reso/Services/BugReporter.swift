import AppKit
import Foundation
import UniformTypeIdentifiers

// MARK: - BugReporter
// Service léger de génération de rapport de bug.
// Collecte les informations système + les logs en mémoire → fichier .log.
// Aucune dépendance externe, aucun envoi réseau.

enum BugReporter {

    // MARK: - Report generation

    /// Génère un rapport texte complet : infos système + derniers logs.
    static func generateReport(logs: [DebugConsoleService.LogEntry]) -> String {
        var lines: [String] = []
        let iso = ISO8601DateFormatter()

        lines.append("=== Rapport de bug Reso ===")
        lines.append("Date    : \(iso.string(from: Date()))")
        lines.append("")

        lines.append("--- Système ---")
        lines.append("macOS   : \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Modèle  : \(machineModel())")
        lines.append("Version : \(appVersion())")
        lines.append("")

        lines.append("--- Logs (\(logs.count) entrées) ---")
        if logs.isEmpty {
            lines.append("(Console de debug non activée — activez-la dans Préférences > Développeur)")
        } else {
            // 150 dernières entrées pour limiter la taille du rapport
            for entry in logs.suffix(150) {
                let ts = iso.string(from: entry.timestamp)
                lines.append("[\(ts)] [\(entry.level.label)] [\(entry.category)] \(entry.message)")
            }
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - Export

    /// Ouvre un NSSavePanel et enregistre le rapport dans un fichier .log.
    @MainActor
    static func export(logs: [DebugConsoleService.LogEntry]) {
        let report = generateReport(logs: logs)

        let panel = NSSavePanel()
        panel.title = "Exporter le rapport de bug"
        panel.nameFieldStringValue = "reso_bug_\(dateStamp()).log"
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try report.write(to: url, atomically: true, encoding: .utf8)
            ResoLogger.log(
                ResoLogger.ui,
                category: "bug_report",
                level: .info,
                "Rapport de bug exporté : \(url.lastPathComponent)"
            )
        } catch {
            ResoLogger.log(
                ResoLogger.ui,
                category: "bug_report",
                level: .error,
                "Impossible d'écrire le rapport : \(error.localizedDescription)"
            )
        }
    }

    // MARK: - Helpers

    private static func appVersion() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "Reso \(version) (\(build))"
    }

    private static func dateStamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd_HHmmss"
        return f.string(from: Date())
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
