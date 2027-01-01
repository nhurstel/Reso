import AppKit

// MARK: - AppRelauncher
// Quits Reso, then opens it again: macOS only reads the language of an app when it launches.

@MainActor
enum AppRelauncher {

    /// Waits for the process to end, so that two copies never use the encrypted files at the same time.
    /// Gives up after ten seconds: if something keeps Reso open, it must not reopen by itself later.
    nonisolated static let script = """
        for _ in $(/usr/bin/seq 100); do
          /bin/kill -0 "$1" 2>/dev/null || exec /usr/bin/open "$2"
          /bin/sleep 0.1
        done
        """

    static func relaunch() {
        let arguments = ["-c", script, "sh", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        Task.detached { _ = try? await ProcessRunner.run("/bin/sh", arguments) }
        // The script must be running before Reso quits.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
    }
}
