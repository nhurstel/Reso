import SwiftUI

// MARK: - HistoryListView
// Profils appliqués, regroupés par jour.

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
                "Historique",
                detail: historyStore.snapshots.isEmpty ? nil : "Profils appliqués : \(historyStore.snapshots.count)"
            ) {
                Button("Supprimer l’historique…") { confirmsClear = true }
                    .buttonStyle(.framed)
                    .disabled(historyStore.snapshots.isEmpty)
            }
            if historyStore.snapshots.isEmpty {
                Rule()
                EmptyState(
                    message: "Aucun profil appliqué",
                    detail: "Appliquer un profil depuis l’écran Profils. L’heure et le résultat sont enregistrés ici.")
            } else {
                table
            }
        }
        .confirmationDialog(
            "Supprimer l’historique ?",
            isPresented: $confirmsClear,
            titleVisibility: .visible
        ) {
            Button("Supprimer l’historique", role: .destructive) { historyStore.clearHistory() }
            Button("Conserver l’historique", role: .cancel) {}
        } message: {
            Text("Toutes les entrées seront supprimées définitivement.")
        }
    }

    // MARK: - Tableau

    private var table: some View {
        VStack(spacing: 0) {
            TableHeader {
                Text("Heure").column(Self.timeColumn)
                Text("Résultat").column(Self.resultColumn)
                Text("Profil").column(Self.profileColumn)
                Text("Interface").column(Self.interfaceColumn)
                Text("Adresse IP").column(Self.addressColumn)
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
                StatusLabel(snapshot.success ? .normal : .alert, snapshot.success ? "Appliqué" : "Échec")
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
            // Aligné sur la colonne du profil.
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
            settings.append("Passerelle : \(snapshot.gateway)")
        }
        if !snapshot.dnsServers.isEmpty {
            settings.append("DNS : \(snapshot.dnsServers.joined(separator: ", "))")
        }
        return settings.isEmpty ? nil : settings.joined(separator: "    ")
    }
}

// MARK: - HistoryDay

struct HistoryDay: Identifiable {
    let date: Date
    let snapshots: [NetworkConfigSnapshot]
    var id: Date { date }

    /// Date absolue : « 29 décembre 2026 ».
    var title: String { Measure.day(date) }

    /// Jours et applications du plus récent au plus ancien.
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
