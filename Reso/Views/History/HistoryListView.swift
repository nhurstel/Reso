import SwiftUI

// MARK: - HistoryListView
// Applied profiles, grouped by day.

struct HistoryListView: View {
    @EnvironmentObject var historyStore: HistoryStore
    @State private var confirmsClear = false

    private static let timeColumn = Column(width: 60)
    private static let resultColumn = Column(width: 84)
    private static let profileColumn = Column()
    private static let interfaceColumn = Column(width: 130)
    private static let addressColumn = Column(width: 150)

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                String(localized: "History"),
                detail: historyStore.snapshots.isEmpty ? nil : String(localized: "Applied profiles: \(historyStore.snapshots.count)")
            ) {
                Button("Delete History…") { confirmsClear = true }
                    .buttonStyle(.framed)
                    .disabled(historyStore.snapshots.isEmpty)
            }
            if historyStore.snapshots.isEmpty {
                Rule()
                EmptyState(
                    message: String(localized: "No profile applied"),
                    detail: String(localized: "Apply a profile from the Profiles screen. The time and the result are recorded here."))
            } else {
                table
            }
        }
        .confirmationDialog(
            "Delete the history?",
            isPresented: $confirmsClear,
            titleVisibility: .visible
        ) {
            Button("Delete History", role: .destructive) { historyStore.clearHistory() }
            Button("Keep History", role: .cancel) {}
        } message: {
            Text("All entries will be permanently deleted.")
        }
    }

    // MARK: - Table

    private var table: some View {
        VStack(spacing: 0) {
            TableHeader {
                Text("Time").column(Self.timeColumn)
                Text("Result").column(Self.resultColumn)
                Text("Profile").column(Self.profileColumn)
                Text("Interface").column(Self.interfaceColumn)
                Text("IP address").column(Self.addressColumn)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(HistoryDay.grouped(historyStore.snapshots)) { day in
                        VStack(alignment: .leading, spacing: 0) {
                            SectionTitle(day.title)
                                .padding(.leading, DashboardTheme.margin)
                                .padding(.top, 14)
                                .padding(.bottom, 5)
                            Rule().padding(.horizontal, DashboardTheme.rowInset)
                        }
                        ForEach(day.snapshots) { row($0) }
                    }
                }
            }
        }
    }

    private func row(_ snapshot: NetworkConfigSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(Measure.tableTime(snapshot.timestamp))
                    .monospacedDigit()
                    .column(Self.timeColumn)
                StatusLabel(snapshot.success ? .normal : .alert, snapshot.success ? String(localized: "Applied") : String(localized: "Failed"))
                    .column(Self.resultColumn)
                Text(snapshot.profileName).column(Self.profileColumn)
                Text(snapshot.interfaceDisplayName).column(Self.interfaceColumn)
                address(snapshot).column(Self.addressColumn)
            }
            Group {
                if let settings = settings(snapshot) { Text(settings) }
                if let error = snapshot.errorMessage { Text(error) }
            }
            .font(DashboardTheme.captionFont)
            .fixedSize(horizontal: false, vertical: true)
            // Aligned with the profile column.
            .padding(.leading, (Self.timeColumn.width ?? 0) + (Self.resultColumn.width ?? 0) + 24)
        }
        .textSelection(.enabled)
        .modifier(RowStyle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func address(_ snapshot: NetworkConfigSnapshot) -> some View {
        if snapshot.ipMode == .dhcp {
            Text("DHCP")
        } else {
            let prefix = snapshot.subnetMask.isEmpty ? "" : "/\(IPValidator.prefixLength(from: snapshot.subnetMask))"
            MonoText(snapshot.ipAddress + prefix)
        }
    }

    private func settings(_ snapshot: NetworkConfigSnapshot) -> String? {
        var settings: [String] = []
        if snapshot.ipMode != .dhcp && !snapshot.gateway.isEmpty {
            settings.append(String(localized: "Gateway: \(snapshot.gateway)"))
        }
        if !snapshot.dnsServers.isEmpty {
            settings.append(String(localized: "DNS: \(snapshot.dnsServers.joined(separator: ", "))"))
        }
        return settings.isEmpty ? nil : settings.joined(separator: "    ")
    }
}

// MARK: - HistoryDay

struct HistoryDay: Identifiable {
    let date: Date
    let snapshots: [NetworkConfigSnapshot]
    var id: Date { date }

    /// Absolute date: "December 29, 2026".
    var title: String { Measure.day(date) }

    /// Days and applications, most recent first.
    static func grouped(_ snapshots: [NetworkConfigSnapshot], calendar: Calendar = .current) -> [HistoryDay] {
        Dictionary(grouping: snapshots) { calendar.startOfDay(for: $0.timestamp) }
            .map { HistoryDay(date: $0.key, snapshots: $0.value.sorted { $0.timestamp > $1.timestamp }) }
            .sorted { $0.date > $1.date }
    }
}

// MARK: - Preview

#Preview {
    HistoryListView()
        .environmentObject(HistoryStore(storage: .ephemeral()))
        .appSurface()
        .frame(width: 780, height: 400)
}
