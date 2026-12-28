import SwiftUI

// MARK: - HistoryTimelineView
// Timeline visuelle des changements de profils réseau.

struct HistoryTimelineView: View {
    @EnvironmentObject var historyStore: HistoryStore
    @State private var selectedSnapshot: NetworkConfigSnapshot?
    @State private var isHoveredId: UUID?

    var body: some View {
        if historyStore.snapshots.isEmpty {
            PlaceholderView(
                title: "Aucun historique",
                icon: "clock.arrow.circlepath",
                description: "Les configurations appliquées apparaîtront ici au fur et à mesure."
            )
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(groupedByDay.enumerated()), id: \.element.date) { dayIndex, day in
                        // Day header
                        HStack(spacing: 10) {
                            Text(dayLabel(day.date))
                                .font(.caption.weight(.bold))
                                .tracking(1.2)
                                .foregroundStyle(DashboardTheme.textTertiary)
                                .textCase(.uppercase)

                            Rectangle()
                                .fill(DashboardTheme.subtleBorder)
                                .frame(height: 1)
                        }
                        .padding(.horizontal, DashboardTheme.contentPadding)
                        .padding(.top, dayIndex == 0 ? 16 : 24)
                        .padding(.bottom, 12)

                        // Timeline entries for this day
                        ForEach(Array(day.snapshots.enumerated()), id: \.element.id) { index, snapshot in
                            let isSelected = selectedSnapshot?.id == snapshot.id
                            Button {
                                withAnimation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
                                    selectedSnapshot = isSelected ? nil : snapshot
                                }
                            } label: {
                                TimelineRow(
                                    snapshot: snapshot,
                                    isFirst: dayIndex == 0 && index == 0,
                                    isLast: dayIndex == groupedByDay.count - 1 && index == day.snapshots.count - 1,
                                    isSelected: isSelected,
                                    isHovered: isHoveredId == snapshot.id
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .onHover { hovering in
                                isHoveredId = hovering ? snapshot.id : nil
                            }
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
    }

    // MARK: - Grouped by day

    private struct DayGroup: Identifiable {
        let date: Date
        let snapshots: [NetworkConfigSnapshot]
        var id: Date { date }
    }

    private var groupedByDay: [DayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: historyStore.snapshots) { snapshot in
            calendar.startOfDay(for: snapshot.timestamp)
        }
        return grouped
            .map { DayGroup(date: $0.key, snapshots: $0.value.sorted { $0.timestamp > $1.timestamp }) }
            .sorted { $0.date > $1.date }
    }

    private func dayLabel(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Aujourd'hui" }
        if calendar.isDateInYesterday(date) { return "Hier" }
        return date.formatted(.dateTime.day().month(.wide).year())
    }
}

// MARK: - TimelineRow

private struct TimelineRow: View {
    let snapshot: NetworkConfigSnapshot
    let isFirst: Bool
    let isLast: Bool
    let isSelected: Bool
    let isHovered: Bool

    private var dotColor: Color {
        snapshot.success ? DashboardTheme.success : DashboardTheme.destructive
    }

    private var profileColor: Color {
        ProfileColor(rawValue: snapshot.profileColor)?.color ?? DashboardTheme.accent
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // Timeline line + dot
            timelineColumn
                .frame(width: 48)

            // Content card
            VStack(alignment: .leading, spacing: 6) {
                // Header: profile name + time
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: snapshot.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(dotColor)

                        Text(snapshot.profileName)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(DashboardTheme.textPrimary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Text(snapshot.timestamp.formatted(date: .omitted, time: .shortened))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(DashboardTheme.textTertiary)
                }

                // Interface + IP info
                HStack(spacing: 8) {
                    Label(snapshot.interfaceDisplayName, systemImage: "antenna.radiowaves.left.and.right")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textSecondary)

                    Text("·")
                        .foregroundStyle(DashboardTheme.textTertiary)

                    MonoText(
                        text: snapshot.ipMode == .dhcp ? "DHCP" : snapshot.ipAddress,
                        color: DashboardTheme.accent,
                        size: 11
                    )
                }

                // Expanded details
                if isSelected {
                    VStack(alignment: .leading, spacing: 8) {
                        DashboardDivider()
                            .padding(.vertical, 4)

                        detailRow("Masque", snapshot.subnetMask)
                        if !snapshot.gateway.isEmpty {
                            detailRow("Passerelle", snapshot.gateway)
                        }
                        if !snapshot.dnsServers.isEmpty {
                            detailRow("DNS", snapshot.dnsServers.joined(separator: ", "))
                        }
                        if let error = snapshot.errorMessage {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(DashboardTheme.destructive)
                                Text(error)
                                    .font(.caption)
                                    .foregroundStyle(DashboardTheme.destructive)
                            }
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: DashboardTheme.cardRadius)
                    .fill(isSelected
                          ? DashboardTheme.accentDim
                          : (isHovered ? DashboardTheme.hoverFill : .clear))
            )
            .glassCard(padding: 0)
            .padding(.trailing, DashboardTheme.contentPadding)
            .padding(.bottom, 8)
        }
    }

    // MARK: - Timeline column

    private var timelineColumn: some View {
        VStack(spacing: 0) {
            // Top line
            Rectangle()
                .fill(isFirst ? .clear : DashboardTheme.subtleBorder)
                .frame(width: 2, height: 14)

            // Dot
            ZStack {
                Circle()
                    .fill(dotColor.opacity(0.2))
                    .frame(width: 16, height: 16)
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
            }

            // Bottom line
            Rectangle()
                .fill(isLast ? .clear : DashboardTheme.subtleBorder)
                .frame(width: 2)
                .frame(maxHeight: .infinity)
        }
        .padding(.leading, DashboardTheme.contentPadding)
    }

    // MARK: - Detail row

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(DashboardTheme.textTertiary)
                .frame(width: 70, alignment: .trailing)

            MonoText(text: value, color: DashboardTheme.textSecondary, size: 11)
        }
    }
}

// MARK: - Preview

#Preview {
    HistoryTimelineView()
        .environmentObject(HistoryStore(storage: .ephemeral()))
        .frame(width: 600, height: 500)
}
