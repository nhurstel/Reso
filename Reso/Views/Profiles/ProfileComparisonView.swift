import SwiftUI

// MARK: - ProfileComparison

/// Settings of two profiles, line by line.
struct ProfileComparison {
    struct Row: Identifiable {
        let label: String
        let first: String
        let second: String

        var id: String { label }
        var isDifferent: Bool { first != second }
    }

    let rows: [Row]
    var differences: [Row] { rows.filter(\.isDifferent) }

    init(_ first: NetworkProfile, _ second: NetworkProfile) {
        func row(_ label: String, _ value: (NetworkProfile) -> String) -> Row {
            func displayed(_ profile: NetworkProfile) -> String {
                let text = value(profile)
                return text.isEmpty ? Measure.absent : text
            }
            return Row(label: label, first: displayed(first), second: displayed(second))
        }
        func manual(_ profile: NetworkProfile, _ value: String) -> String {
            profile.ipMode == .staticIP ? value : String(localized: "Automatic")
        }
        func manualIPv6(_ profile: NetworkProfile, _ value: String) -> String {
            profile.ipv6Mode == .manual ? value : profile.ipv6Mode.label
        }
        rows = [
            row(String(localized: "Interface")) { "\($0.interfaceDisplayName) (\($0.interfaceName))" },
            row(String(localized: "Group"), \.groupName),
            row(String(localized: "IPv4 mode"), \.ipMode.label),
            row(String(localized: "IP address")) { manual($0, $0.ipAddress) },
            row(String(localized: "Subnet mask")) { manual($0, $0.subnetMask) },
            row(String(localized: "Gateway")) { manual($0, $0.gateway) },
            row(String(localized: "DNS servers"), \.dnsDisplay),
            row(String(localized: "Search domains")) { $0.searchDomains.joined(separator: ", ") },
            row(String(localized: "IPv6 mode"), \.ipv6Mode.label),
            row(String(localized: "IPv6 address")) { manualIPv6($0, $0.ipv6Address) },
            row(String(localized: "Prefix length")) { manualIPv6($0, $0.ipv6PrefixLength) },
            row(String(localized: "IPv6 gateway")) { manualIPv6($0, $0.ipv6Gateway) },
            row(String(localized: "Proxy"), \.proxyDisplay),
            row(String(localized: "Wi-Fi switching"), \.autoSwitchDisplay)
        ]
    }
}

// MARK: - ProfileComparisonView

struct ProfileComparisonView: View {
    @EnvironmentObject var profileStore: ProfileStore
    /// Identifiers, not copies: a change to the profile appears immediately.
    @State private var firstID: UUID?
    @State private var secondID: UUID?
    @State private var showsDifferencesOnly = false

    private static let labelColumn = Column(width: 160)
    private static let markColumn = Column(width: 14, alignment: .center)
    private static let valueColumn = Column()

    private var first: NetworkProfile? {
        profileStore.profile(id: firstID) ?? profileStore.profiles.first { $0.id != secondID }
    }

    private var second: NetworkProfile? {
        if let chosen = profileStore.profile(id: secondID), chosen.id != first?.id { return chosen }
        return profileStore.profiles.first { $0.id != first?.id }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let first, let second {
                content(first, second, ProfileComparison(first, second))
            } else {
                PageHeader("A/B")
                Rule()
                EmptyState(
                    message: String(localized: "Nothing to compare"),
                    detail: String(localized: "Create another profile. Comparing requires two profiles."))
            }
        }
    }

    @ViewBuilder
    private func content(_ first: NetworkProfile, _ second: NetworkProfile, _ comparison: ProfileComparison) -> some View {
        PageHeader("A/B") {
            Toggle("Hide identical settings", isOn: $showsDifferencesOnly).toggleStyle(.square)
        }
        TableHeader {
            Text("Setting").column(Self.labelColumn)
            Text("").column(Self.markColumn)
            profileMenu(String(localized: "Profile 1"), current: first, other: second) { firstID = $0; secondID = second.id }
                .column(Self.valueColumn)
            profileMenu(String(localized: "Profile 2"), current: second, other: first) { secondID = $0; firstID = first.id }
                .column(Self.valueColumn)
        }
        if comparison.differences.isEmpty && showsDifferencesOnly {
            EmptyState(message: String(localized: "No difference"), detail: String(localized: "Both profiles have the same settings."))
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(showsDifferencesOnly ? comparison.differences : comparison.rows, content: row)
                }
            }
        }
    }

    private func row(_ row: ProfileComparison.Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(row.label).column(Self.labelColumn)
            Text(row.isDifferent ? "≠" : "").column(Self.markColumn)
            value(row.first)
            value(row.second)
        }
        .fontWeight(row.isDifferent ? .bold : nil)
        .modifier(RowStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.label)
        .accessibilityValue(row.isDifferent ? "Different: \(row.first), \(row.second)" : "Identical: \(row.first)")
    }

    private func value(_ text: String) -> some View {
        Text(text)
            .font(DashboardTheme.dataFont)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func profileMenu(
        _ label: String, current: NetworkProfile, other: NetworkProfile, select: @escaping @MainActor (UUID) -> Void
    ) -> some View {
        SelectMenu(
            label: label,
            options: profileStore.profiles.map(\.id).filter { $0 != other.id },
            selection: Binding(get: { current.id }, set: { select($0) }),
            title: { profileStore.profile(id: $0)?.name ?? "" })
    }
}

// MARK: - Preview

#Preview {
    ProfileComparisonView()
        .environmentObject(ProfileStore(storage: .ephemeral()))
        .appSurface()
        .frame(width: 700, height: 500)
}
