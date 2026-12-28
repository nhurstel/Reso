import SwiftUI

// MARK: - DebugConsoleView
// Panel de logs intégré en bas de la fenêtre principale.

struct DebugConsoleView: View {
    @EnvironmentObject var console: DebugConsoleService
    @State private var isCollapsed = false
    @State private var consoleHeight: CGFloat = 200

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            // Barre de titre
            consoleToolbar

            if !isCollapsed {
                DashboardDivider()

                // Contenu des logs
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(console.filteredEntries) { entry in
                                ConsoleLogRow(entry: entry)
                                    .id(entry.id)
                            }
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 8)
                    }
                    .onChange(of: console.entries.count) { _ in
                        if let last = console.filteredEntries.last {
                            withAnimation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.15)) {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }
                .frame(height: consoleHeight)
            }
        }
        .background(DashboardTheme.surfaceBase)
    }

    // MARK: - Toolbar

    private var consoleToolbar: some View {
        HStack(spacing: 8) {
            // Titre
            HStack(spacing: 6) {
                Image(systemName: "terminal")
                    .font(.caption2)
                    .foregroundStyle(DashboardTheme.accentText)
                Text("CONSOLE")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(DashboardTheme.textTertiary)
            }

            // Badge nombre d'entrées
            Text("\(console.filteredEntries.count)")
                .font(.caption2.bold())
                .foregroundStyle(DashboardTheme.accentText)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(DashboardTheme.accentDim, in: Capsule())

            Spacer()

            if !isCollapsed {
                // Filtre catégorie
                Menu {
                    Button("Toutes") {
                        console.filterCategory = nil
                    }
                    Divider()
                    ForEach(console.availableCategories, id: \.self) { cat in
                        Button(cat) {
                            console.filterCategory = cat
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.caption2)
                        Text(console.filterCategory ?? "Catégorie")
                            .font(.caption2)
                    }
                    .foregroundStyle(console.filterCategory != nil ? DashboardTheme.accentText : DashboardTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(DashboardTheme.subtleBorder, in: RoundedRectangle(cornerRadius: 4))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Filtre niveau
                Menu {
                    Button("Tous") {
                        console.filterLevel = nil
                    }
                    Divider()
                    ForEach(DebugConsoleService.LogLevel.allCases) { level in
                        Button {
                            console.filterLevel = level
                        } label: {
                            Label(level.label, systemImage: level.icon)
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: console.filterLevel?.icon ?? "slider.horizontal.3")
                            .font(.caption2)
                        Text(console.filterLevel?.label ?? "Niveau")
                            .font(.caption2)
                    }
                    .foregroundStyle(console.filterLevel != nil ? DashboardTheme.accentText : DashboardTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(DashboardTheme.subtleBorder, in: RoundedRectangle(cornerRadius: 4))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Bouton clear
                Button {
                    console.clear()
                } label: {
                    Image(systemName: "trash")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .help("Effacer le journal")
            }

            // Bouton collapse/expand
            Button {
                withAnimation(DashboardTheme.prefersReducedMotion ? nil : .easeInOut(duration: 0.2)) {
                    isCollapsed.toggle()
                }
            } label: {
                Image(systemName: isCollapsed ? "chevron.up" : "chevron.down")
                    .font(.caption2)
                    .foregroundStyle(DashboardTheme.textSecondary)
            }
            .buttonStyle(.plain)
            .help(isCollapsed ? "Afficher la console" : "Réduire la console")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

// MARK: - Console Log Row

struct ConsoleLogRow: View {
    let entry: DebugConsoleService.LogEntry

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            // Timestamp
            Text(Self.timeFormatter.string(from: entry.timestamp))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(DashboardTheme.textTertiary)
                .frame(width: 76, alignment: .leading)

            // Level icon
            Image(systemName: entry.level.icon)
                .font(.system(size: 9))
                .foregroundStyle(entry.level.color)
                .frame(width: 12)

            // Category badge
            Text(entry.category.uppercased())
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(DashboardTheme.accentText)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(DashboardTheme.accentDim, in: RoundedRectangle(cornerRadius: 3))

            // Message
            Text(entry.message)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(entry.level.color)
                .lineLimit(3)
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 4)
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: 0) {
        Spacer()
        DashboardDivider()
        DebugConsoleView()
    }
    .environmentObject({
        let console = DebugConsoleService()
        console.log("Application démarrée", category: "ui", level: .info)
        console.log("3 profils chargés", category: "profiles", level: .info)
        console.log("SSID initial : MonWiFi", category: "autoswitch", level: .info)
        console.log("networksetup -setdhcp Wi-Fi", category: "apply", level: .debug)
        console.log("Profil 'Bureau' appliqué via sudo", category: "apply", level: .info)
        console.log("Validation sudoers échouée", category: "apply", level: .warning)
        console.log("Erreur réseau : timeout", category: "network", level: .error)
        return console
    }())
    .frame(width: 800, height: 400)
    .background(DashboardTheme.background)
}
