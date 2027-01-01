import SwiftUI

// MARK: - DebugConsoleView
// Command log, at the bottom of the main window.

struct DebugConsoleView: View {
    @EnvironmentObject var console: DebugConsoleService
    @State private var isCollapsed = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if !isCollapsed {
                Rule()
                journal.frame(height: 180)
            }
        }
    }

    // MARK: - Bar

    private var toolbar: some View {
        HStack(alignment: .fieldLine, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                SectionTitle(String(localized: "Console"))
                Text("Messages: \(console.filteredEntries.count) of \(console.entries.count)").monospacedDigit()
            }
            .padding(.bottom, 7)
            Spacer()
            if !isCollapsed {
                SelectMenu(
                    label: String(localized: "Category"),
                    options: [nil] + console.availableCategories.map(Optional.some),
                    selection: $console.filterCategory,
                    title: { $0 ?? String(localized: "All categories") })
                SelectMenu(
                    label: String(localized: "Level"),
                    options: [nil] + DebugConsoleService.LogLevel.allCases.map(Optional.some),
                    selection: $console.filterLevel,
                    title: { $0?.title ?? String(localized: "All levels") })
                Button("Clear Log") { console.clear() }
                    .buttonStyle(.compact)
                    .disabled(console.entries.isEmpty)
            }
            Button(isCollapsed ? "Expand Console" : "Collapse Console") { isCollapsed.toggle() }
                .buttonStyle(.compact)
        }
        .padding(.horizontal, DashboardTheme.margin)
        .padding(.vertical, 8)
    }

    // MARK: - Log

    private var journal: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(console.filteredEntries) { entry in
                        ConsoleLogRow(entry: entry).id(entry.id)
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, DashboardTheme.margin)
            }
            .onChange(of: console.entries.count) { _ in
                if let last = console.filteredEntries.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }
}

// MARK: - ConsoleLogRow

private struct ConsoleLogRow: View {
    let entry: DebugConsoleService.LogEntry

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    /// Only the levels that need checking have a symbol.
    private var status: StatusLevel? {
        switch entry.level {
        case .error:        return .critical
        case .warning:      return .alert
        case .info, .debug: return nil
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(Self.timeFormatter.string(from: entry.timestamp))
                .font(DashboardTheme.dataFont)
                .column(Column(width: 98))
            Group {
                if let status {
                    StatusLabel(status, entry.level.title)
                } else {
                    Text(entry.level.title)
                }
            }
            .column(Column(width: 120))
            Text(entry.category).column(Column(width: 90))
            MonoText(entry.message)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Preview

#Preview {
    DebugConsoleView()
        .environmentObject({
            let console = DebugConsoleService()
            console.log("Application started", category: "ui", level: .info)
            console.log("networksetup -setdhcp Wi-Fi", category: "apply", level: .debug)
            console.log("Sudoers validation failed", category: "apply", level: .warning)
            console.log("Network error: timeout", category: "network", level: .error)
            return console
        }())
        .appSurface()
        .frame(width: 800, height: 240)
}
