import SwiftUI
import WidgetKit

// MARK: - Large Widget
// Affiche : interface + IP + sparkline débit + profils favoris

struct LargeWidgetView: View {
    let data: WidgetData

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 6) {
                WidgetResoLogo(size: 20)
                Text("reso")
                    .font(.caption.weight(.medium))
                    .tracking(1.5)
                    .foregroundStyle(Color(hex: "#F7F5F2"))
                Spacer()
                Circle()
                    .fill(data.isConnected ? Color(hex: "#66BB6A") : Color(hex: "#EF5350"))
                    .frame(width: 6, height: 6)
            }

            // Interface info + sparkline
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    if let name = data.activeInterfaceName {
                        HStack(spacing: 6) {
                            Image(systemName: interfaceIcon)
                                .font(.system(size: 13))
                                .foregroundStyle(Color(hex: "#FF9A76"))
                            Text(name)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Color(hex: "#F7F5F2"))
                        }
                        if let ip = data.activeIP {
                            Text(ip)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(Color(hex: "#A89E9E"))
                        }
                        if let ssid = data.ssid {
                            Text(ssid)
                                .font(.caption2)
                                .foregroundStyle(Color(hex: "#6B6165"))
                        }
                    } else {
                        Text("Non connecté")
                            .font(.callout)
                            .foregroundStyle(Color(hex: "#A89E9E"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Mini sparkline
                VStack(alignment: .trailing, spacing: 2) {
                    Text("DÉBIT")
                        .font(.system(size: 8, weight: .bold))
                        .tracking(1)
                        .foregroundStyle(Color(hex: "#6B6165"))

                    if let samples = data.throughputSamples, !samples.isEmpty {
                        SparklineView(samples: samples)
                            .frame(height: 36)
                    } else {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.white.opacity(0.04))
                            .frame(height: 36)
                            .overlay {
                                Text("—")
                                    .font(.caption2)
                                    .foregroundStyle(Color(hex: "#6B6165"))
                            }
                    }

                    HStack(spacing: 6) {
                        HStack(spacing: 2) {
                            Circle().fill(Color(hex: "#FF9A76")).frame(width: 3, height: 3)
                            Text("Entrant").font(.system(size: 7, weight: .medium)).foregroundStyle(Color(hex: "#6B6165"))
                        }
                        HStack(spacing: 2) {
                            Circle().fill(Color(hex: "#FFDBC1")).frame(width: 3, height: 3)
                            Text("Sortant").font(.system(size: 7, weight: .medium)).foregroundStyle(Color(hex: "#6B6165"))
                        }
                    }
                }
                .frame(width: 100)
            }

            // Divider
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 0.5)

            // Profils favoris
            VStack(alignment: .leading, spacing: 4) {
                Text("FAVORIS")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(Color(hex: "#6B6165"))

                if let favorites = data.favoriteProfiles, !favorites.isEmpty {
                    ForEach(favorites.prefix(4)) { profile in
                        FavoriteProfileRow(profile: profile)
                    }
                } else {
                    Text("Aucun profil favori")
                        .font(.caption)
                        .foregroundStyle(Color(hex: "#6B6165"))
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 8)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(2)
    }

    private var interfaceIcon: String {
        switch data.interfaceType {
        case "wifi":     return "wifi"
        case "ethernet": return "cable.connector.horizontal"
        default:         return "network"
        }
    }
}

// MARK: - Favorite Profile Row

struct FavoriteProfileRow: View {
    let profile: WidgetData.FavoriteProfileInfo

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: profile.icon)
                .font(.system(size: 11))
                .foregroundStyle(profileColor)
                .frame(width: 20, height: 20)
                .background(profileColor.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 4))

            VStack(alignment: .leading, spacing: 1) {
                Text(profile.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color(hex: "#F7F5F2"))
                    .lineLimit(1)
                Text(profile.summary)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Color(hex: "#A89E9E"))
                    .lineLimit(1)
            }

            Spacer()

            Text(profile.interfaceName)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Color(hex: "#6B6165"))
        }
        .padding(.vertical, 2)
    }

    private var profileColor: Color {
        switch profile.colorName {
        case "blue":   return Color(hex: "#42A5F5")
        case "green":  return Color(hex: "#66BB6A")
        case "red":    return Color(hex: "#EF5350")
        case "orange": return Color(hex: "#FF9A76")
        case "purple": return Color(hex: "#AB47BC")
        case "yellow": return Color(hex: "#FFCA28")
        case "teal":   return Color(hex: "#26A69A")
        case "pink":   return Color(hex: "#EC407A")
        default:       return Color(hex: "#FF9A76")
        }
    }
}
