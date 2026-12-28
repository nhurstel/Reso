import SwiftUI

// MARK: - HistoryListView
// Affiche l'historique des configurations réseau appliquées.

struct HistoryListView: View {
    @EnvironmentObject var historyStore: HistoryStore
    @State private var showClearConfirmation = false
    @State private var viewMode: HistoryViewMode = .timeline

    enum HistoryViewMode: String, CaseIterable {
        case timeline = "Timeline"
        case list = "Liste"

        var icon: String {
            switch self {
            case .timeline: return "chart.line.text.clipboard"
            case .list: return "list.bullet"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Historique")
                    .font(.title3.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)

                if !historyStore.snapshots.isEmpty {
                    PillBadge(
                        text: "\(historyStore.snapshots.count)",
                        color: DashboardTheme.textSecondary
                    )
                }

                Spacer()

                // View mode picker
                if !historyStore.snapshots.isEmpty {
                    Picker("", selection: $viewMode) {
                        ForEach(HistoryViewMode.allCases, id: \.self) { mode in
                            Label(mode.rawValue, systemImage: mode.icon)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 160)
                    .accessibilityLabel("Mode d'affichage")
                }

                Button {
                    showClearConfirmation = true
                } label: {
                    Label("Effacer", systemImage: "trash")
                        .font(.caption)
                }
                .buttonStyle(DashboardDestructiveButtonStyle())
                .disabled(historyStore.snapshots.isEmpty)
                .help("Effacer tout l'historique")
            }
            .padding(.horizontal, DashboardTheme.contentPadding)
            .padding(.vertical, 12)

            DashboardDivider()

            if historyStore.snapshots.isEmpty {
                PlaceholderView(
                    title: "Aucun historique",
                    icon: "clock.arrow.circlepath",
                    description: "Les configurations appliquées apparaîtront ici au fur et à mesure."
                )
            } else {
                switch viewMode {
                case .timeline:
                    HistoryTimelineView()
                case .list:
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(historyStore.snapshots) { snapshot in
                                HistoryRowView(snapshot: snapshot)
                            }
                        }
                        .padding(.vertical, 12)
                        .padding(.horizontal, DashboardTheme.contentPadding)
                    }
                }
            }
        }
        .background(DashboardTheme.background)
        .confirmationDialog(
            "Effacer tout l'historique ?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("Effacer", role: .destructive) {
                historyStore.clearHistory()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Toutes les entrées d'historique seront supprimées. Cette action est irréversible.")
        }
    }
}

// MARK: - HistoryRowView

struct HistoryRowView: View {
    let snapshot: NetworkConfigSnapshot
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 14) {
            // Indicateur succès/échec
            ZStack {
                Circle()
                    .fill(snapshot.success ? DashboardTheme.success.opacity(0.12) : DashboardTheme.destructive.opacity(0.12))
                    .frame(width: 40, height: 40)
                Image(systemName: snapshot.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(snapshot.success ? DashboardTheme.success : DashboardTheme.destructive)
            }

            // Détails
            VStack(alignment: .leading, spacing: 3) {
                Text(snapshot.profileName)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(DashboardTheme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    MonoText(text: snapshot.interfaceDisplayName, color: DashboardTheme.textSecondary, size: 11)
                    Text("·")
                        .foregroundStyle(DashboardTheme.textTertiary)
                    MonoText(
                        text: snapshot.ipMode == .dhcp ? "DHCP" : snapshot.ipAddress,
                        color: DashboardTheme.textSecondary,
                        size: 11
                    )
                }

                if !snapshot.dnsServers.isEmpty {
                    Text("DNS : \(snapshot.dnsServers.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textSecondary)
                        .lineLimit(1)
                }

                if let error = snapshot.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.destructive)
                        .lineLimit(2)
                }
            }

            Spacer()

            // Timestamp
            VStack(alignment: .trailing, spacing: 2) {
                Text(snapshot.timestamp.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2)
                    .foregroundStyle(DashboardTheme.textSecondary)
                Text(snapshot.timestamp.formatted(date: .omitted, time: .shortened))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(DashboardTheme.textTertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: DashboardTheme.cardRadius)
                .fill(isHovered ? DashboardTheme.hoverFill : .clear)
        )
        .glassCard(padding: 0)
        .animation(DashboardTheme.prefersReducedMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Preview

#Preview {
    HistoryListView()
        .environmentObject(HistoryStore(storage: .ephemeral()))
        .frame(width: 600, height: 400)
}
