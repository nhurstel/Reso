import SwiftUI
import WidgetKit

// MARK: - Small Widget
// Affiche : logo Reso + interface active + IP + statut

struct SmallWidgetView: View {
    let data: WidgetData

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header avec logo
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

            Spacer()

            // Interface active
            if let name = data.activeInterfaceName {
                HStack(spacing: 6) {
                    Image(systemName: interfaceIcon)
                        .font(.system(size: 14))
                        .foregroundStyle(Color(hex: "#FF9A76"))
                    Text(name)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Color(hex: "#F7F5F2"))
                        .lineLimit(1)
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
                        .lineLimit(1)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: "network.slash")
                        .font(.title3)
                        .foregroundStyle(Color(hex: "#EF5350"))
                    Text("Non connecté")
                        .font(.caption)
                        .foregroundStyle(Color(hex: "#A89E9E"))
                }
            }
        }
        .padding(2)
    }

    private var interfaceIcon: String {
        switch data.interfaceType {
        case "wifi":     return "wifi"
        case "ethernet": return "cable.connector.horizontal"
        case "thunderbolt": return "bolt"
        default:         return "network"
        }
    }
}
