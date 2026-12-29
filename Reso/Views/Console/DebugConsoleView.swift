import SwiftUI

// MARK: - DebugConsoleView
// Journal des commandes, en bas de la fenêtre principale.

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

    // MARK: - Barre

    private var toolbar: some View {
        HStack(alignment: .fieldLine, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                SectionTitle("Console")
                Text("Messages : \(console.filteredEntries.count) sur \(console.entries.count)").monospacedDigit()
            }
            .padding(.bottom, 7)
            Spacer()
            if !isCollapsed {
                SelectMenu(
                    label: "Catégorie",
                    options: [nil] + console.availableCategories.map(Optional.some),
                    selection: $console.filterCategory,
                    title: { $0 ?? "Toutes les catégories" })
                SelectMenu(
                    label: "Niveau",
                    options: [nil] + DebugConsoleService.LogLevel.allCases.map(Optional.some),
                    selection: $console.filterLevel,
                    title: { $0?.title ?? "Tous les niveaux" })
                Button("Vider le journal") { console.clear() }
                    .buttonStyle(.compact)
                    .disabled(console.entries.isEmpty)
            }
            Button(isCollapsed ? "Déplier la console" : "Replier la console") { isCollapsed.toggle() }
                .buttonStyle(.compact)
        }
        .padding(.horizontal, DashboardTheme.margin)
        .padding(.vertical, 8)
    }

    // MARK: - Journal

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

    /// Seuls les niveaux qui demandent une vérification portent un symbole.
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
            console.log("Application démarrée", category: "ui", level: .info)
            console.log("networksetup -setdhcp Wi-Fi", category: "apply", level: .debug)
            console.log("Validation sudoers échouée", category: "apply", level: .warning)
            console.log("Erreur réseau : délai dépassé", category: "network", level: .error)
            return console
        }())
        .appSurface()
        .frame(width: 800, height: 240)
}
