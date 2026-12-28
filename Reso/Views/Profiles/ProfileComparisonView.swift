import SwiftUI

// MARK: - ProfileComparisonView
// Comparaison côte à côte de deux profils réseau.

struct ProfileComparisonView: View {
    @EnvironmentObject var profileStore: ProfileStore
    @State private var leftProfile: NetworkProfile?
    @State private var rightProfile: NetworkProfile?

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Comparaison des profils")
                    .font(.title3.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)
                Spacer()
            }
            .padding(.horizontal, DashboardTheme.contentPadding)
            .padding(.vertical, 12)

            DashboardDivider()

            // Profile selectors
            HStack(spacing: 16) {
                profilePicker(selection: $leftProfile, label: "Profil A", excludeId: rightProfile?.id)
                    .frame(maxWidth: .infinity)

                Image(systemName: "arrow.left.arrow.right")
                    .font(.title3)
                    .foregroundStyle(DashboardTheme.textTertiary)

                profilePicker(selection: $rightProfile, label: "Profil B", excludeId: leftProfile?.id)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, DashboardTheme.contentPadding)
            .padding(.vertical, 16)

            DashboardDivider()

            // Comparison content
            if let left = leftProfile, let right = rightProfile {
                ScrollView {
                    VStack(spacing: 0) {
                        comparisonSection("Général", rows: [
                            CompRow("Nom", left.name, right.name),
                            CompRow("Interface", left.interfaceDisplayName, right.interfaceDisplayName),
                            CompRow("Groupe", left.groupName.isEmpty ? "—" : left.groupName, right.groupName.isEmpty ? "—" : right.groupName),
                        ])

                        comparisonSection("IPv4", rows: [
                            CompRow("Mode IP", left.ipMode.rawValue, right.ipMode.rawValue),
                            CompRow("Adresse IP", left.ipMode == .dhcp ? "Auto" : left.ipAddress, right.ipMode == .dhcp ? "Auto" : right.ipAddress),
                            CompRow("Masque", left.ipMode == .dhcp ? "Auto" : left.subnetMask, right.ipMode == .dhcp ? "Auto" : right.subnetMask),
                            CompRow("Passerelle", left.ipMode == .dhcp ? "Auto" : (left.gateway.isEmpty ? "—" : left.gateway), right.ipMode == .dhcp ? "Auto" : (right.gateway.isEmpty ? "—" : right.gateway)),
                        ])

                        comparisonSection("DNS", rows: [
                            CompRow("Serveurs DNS", left.dnsDisplay, right.dnsDisplay),
                            CompRow("Domaines", left.searchDomains.isEmpty ? "—" : left.searchDomains.joined(separator: ", "), right.searchDomains.isEmpty ? "—" : right.searchDomains.joined(separator: ", ")),
                        ])

                        comparisonSection("IPv6", rows: [
                            CompRow("Mode IPv6", left.ipv6Mode.rawValue, right.ipv6Mode.rawValue),
                            CompRow("Adresse IPv6", left.ipv6Mode == .manual ? left.ipv6Address : "Auto", right.ipv6Mode == .manual ? right.ipv6Address : "Auto"),
                            CompRow("Longueur du préfixe", left.ipv6Mode == .manual ? left.ipv6PrefixLength : "Auto", right.ipv6Mode == .manual ? right.ipv6PrefixLength : "Auto"),
                        ])

                        comparisonSection("Proxy", rows: [
                            CompRow("Proxy", left.proxyDisplay, right.proxyDisplay),
                        ])

                        comparisonSection("AutoSwitch", rows: [
                            CompRow("AutoSwitch", left.autoSwitchDisplay, right.autoSwitchDisplay),
                            CompRow("Priorité", left.isAutoSwitchEnabled ? "\(left.autoSwitchPriority)" : "—", right.isAutoSwitchEnabled ? "\(right.autoSwitchPriority)" : "—"),
                        ])
                    }
                    .padding(.vertical, 16)
                }
            } else {
                Spacer()
                PlaceholderView(
                    title: "Deux profils requis",
                    icon: "square.split.2x1",
                    description: "Sélectionner un profil dans chaque colonne pour afficher les différences."
                )
                Spacer()
            }
        }
        .background(DashboardTheme.background)
    }

    // MARK: - Profile Picker

    private func profilePicker(selection: Binding<NetworkProfile?>, label: String, excludeId: UUID?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption.weight(.bold))
                .tracking(1.2)
                .foregroundStyle(DashboardTheme.textTertiary)
                .textCase(.uppercase)

            Menu {
                ForEach(profileStore.profiles.filter { $0.id != excludeId }) { profile in
                    Button {
                        selection.wrappedValue = profile
                    } label: {
                        Label(profile.name, systemImage: profile.icon)
                    }
                }
            } label: {
                HStack {
                    if let profile = selection.wrappedValue {
                        Image(systemName: profile.icon)
                            .foregroundStyle(profile.profileColor.color)
                        Text(profile.name)
                            .foregroundStyle(DashboardTheme.textPrimary)
                    } else {
                        Text("Sélectionner un profil…")
                            .foregroundStyle(DashboardTheme.textTertiary)
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.textTertiary)
                }
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: DashboardTheme.inputRadius)
                        .fill(DashboardTheme.inputFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DashboardTheme.inputRadius)
                        .strokeBorder(DashboardTheme.subtleBorder, lineWidth: 0.5)
                )
            }
            .menuStyle(.borderlessButton)
        }
    }

    // MARK: - Comparison Section

    private func comparisonSection(_ title: String, rows: [CompRow]) -> some View {
        VStack(spacing: 0) {
            SectionHeader(title)

            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                comparisonRow(row)
            }
        }
    }

    private func comparisonRow(_ row: CompRow) -> some View {
        let isDifferent = row.leftValue != row.rightValue

        return HStack(spacing: 0) {
            // Label
            Text(row.label)
                .font(.caption.weight(.medium))
                .foregroundStyle(DashboardTheme.textTertiary)
                .frame(width: 110, alignment: .trailing)
                .padding(.trailing, 12)

            // Left value
            Text(row.leftValue)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(isDifferent ? DashboardTheme.accentText : DashboardTheme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(2)

            // Diff indicator
            if isDifferent {
                Image(systemName: "arrowtriangle.left.and.line.vertical.and.arrowtriangle.right")
                    .font(.caption2)
                    .foregroundStyle(DashboardTheme.warning)
                    .frame(width: 20)
            } else {
                Image(systemName: "equal")
                    .font(.caption2)
                    .foregroundStyle(DashboardTheme.success.opacity(0.5))
                    .frame(width: 20)
            }

            // Right value
            Text(row.rightValue)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(isDifferent ? DashboardTheme.accentText : DashboardTheme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(2)
        }
        .padding(.horizontal, DashboardTheme.contentPadding)
        .padding(.vertical, 6)
        .background(isDifferent ? DashboardTheme.warning.opacity(0.04) : .clear)
    }
}

// MARK: - CompRow

private struct CompRow {
    let label: String
    let leftValue: String
    let rightValue: String

    init(_ label: String, _ leftValue: String, _ rightValue: String) {
        self.label = label
        self.leftValue = leftValue
        self.rightValue = rightValue
    }
}

// MARK: - Preview

#Preview {
    ProfileComparisonView()
        .environmentObject(ProfileStore(storage: .ephemeral()))
        .frame(width: 800, height: 600)
}
