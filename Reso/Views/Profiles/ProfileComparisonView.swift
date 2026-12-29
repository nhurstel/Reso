import SwiftUI

// MARK: - ProfileComparison

/// Réglages de deux profils, ligne à ligne.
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
            profile.ipMode == .staticIP ? value : "Automatique"
        }
        func manualIPv6(_ profile: NetworkProfile, _ value: String) -> String {
            profile.ipv6Mode == .manual ? value : profile.ipv6Mode.rawValue
        }
        rows = [
            row("Interface") { "\($0.interfaceDisplayName) (\($0.interfaceName))" },
            row("Groupe", \.groupName),
            row("Mode IPv4", \.ipMode.rawValue),
            row("Adresse IP") { manual($0, $0.ipAddress) },
            row("Masque") { manual($0, $0.subnetMask) },
            row("Passerelle") { manual($0, $0.gateway) },
            row("Serveurs DNS", \.dnsDisplay),
            row("Domaines de recherche") { $0.searchDomains.joined(separator: ", ") },
            row("Mode IPv6", \.ipv6Mode.rawValue),
            row("Adresse IPv6") { manualIPv6($0, $0.ipv6Address) },
            row("Longueur du préfixe") { manualIPv6($0, $0.ipv6PrefixLength) },
            row("Proxy", \.proxyDisplay),
            row("Application automatique", \.autoSwitchDisplay)
        ]
    }
}

// MARK: - ProfileComparisonView

struct ProfileComparisonView: View {
    @EnvironmentObject var profileStore: ProfileStore
    /// Des identifiants, pas des copies : une modification du profil est affichée aussitôt.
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
                PageHeader("Comparaison")
                Rule()
                EmptyState(
                    message: "Aucune comparaison possible",
                    detail: "Créer un autre profil. La comparaison nécessite deux profils.")
            }
        }
    }

    @ViewBuilder
    private func content(_ first: NetworkProfile, _ second: NetworkProfile, _ comparison: ProfileComparison) -> some View {
        PageHeader("Comparaison", detail: "Différences : \(comparison.differences.count) sur \(comparison.rows.count)") {
            Toggle("Masquer réglages identiques", isOn: $showsDifferencesOnly).toggleStyle(.square)
        }
        TableHeader {
            Text("Réglage").column(Self.labelColumn)
            Text("").column(Self.markColumn)
            profileMenu("Premier profil", current: first, other: second) { firstID = $0; secondID = second.id }
                .column(Self.valueColumn)
            profileMenu("Second profil", current: second, other: first) { secondID = $0; firstID = first.id }
                .column(Self.valueColumn)
        }
        if comparison.differences.isEmpty && showsDifferencesOnly {
            EmptyState(message: "Aucune différence", detail: "Les deux profils ont les mêmes réglages.")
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
        .accessibilityValue(row.isDifferent ? "Différent : \(row.first), \(row.second)" : "Identique : \(row.first)")
    }

    private func value(_ text: String) -> some View {
        Text(text)
            .font(DashboardTheme.dataFont)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func profileMenu(
        _ label: String, current: NetworkProfile, other: NetworkProfile, select: @escaping (UUID) -> Void
    ) -> some View {
        SelectMenu(
            label: label,
            options: profileStore.profiles.map(\.id).filter { $0 != other.id },
            selection: Binding(get: { current.id }, set: select),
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
