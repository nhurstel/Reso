import SwiftUI
import WidgetKit

// MARK: - Medium Widget
// Affiche : interface + IP + mini sparkline débit

struct MediumWidgetView: View {
    let data: WidgetData

    var body: some View {
        HStack(spacing: 12) {
            // Partie gauche — infos réseau
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    WidgetResoLogo(size: 18)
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

            // Partie droite — sparkline
            VStack(alignment: .trailing, spacing: 4) {
                Text("DÉBIT")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(Color(hex: "#6B6165"))

                if let samples = data.throughputSamples, !samples.isEmpty {
                    SparklineView(samples: samples)
                        .frame(height: 50)
                } else {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.white.opacity(0.04))
                        .frame(height: 50)
                        .overlay {
                            Text("—")
                                .font(.caption2)
                                .foregroundStyle(Color(hex: "#6B6165"))
                        }
                }

                HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        Circle().fill(Color(hex: "#FF9A76")).frame(width: 4, height: 4)
                        Text("Entrant").font(.system(size: 8, weight: .medium)).foregroundStyle(Color(hex: "#6B6165"))
                    }
                    HStack(spacing: 2) {
                        Circle().fill(Color(hex: "#FFDBC1")).frame(width: 4, height: 4)
                        Text("Sortant").font(.system(size: 8, weight: .medium)).foregroundStyle(Color(hex: "#6B6165"))
                    }
                }
            }
            .frame(width: 120)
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

// MARK: - Sparkline (lightweight path drawing)

struct SparklineView: View {
    let samples: [WidgetData.ThroughputSample]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let maxVal = max(
                samples.map(\.bytesIn).max() ?? 1,
                samples.map(\.bytesOut).max() ?? 1
            )
            let safeMax = max(maxVal, 1)

            // IN line
            Path { path in
                drawLine(path: &path, values: samples.map(\.bytesIn), max: safeMax, width: w, height: h)
            }
            .stroke(Color(hex: "#FF9A76"), lineWidth: 1.5)

            // OUT line
            Path { path in
                drawLine(path: &path, values: samples.map(\.bytesOut), max: safeMax, width: w, height: h)
            }
            .stroke(Color(hex: "#FFDBC1").opacity(0.7), lineWidth: 1)
        }
    }

    private func drawLine(path: inout Path, values: [Double], max: Double, width: CGFloat, height: CGFloat) {
        guard values.count > 1 else { return }
        let step = width / CGFloat(values.count - 1)
        for (i, val) in values.enumerated() {
            let x = CGFloat(i) * step
            let y = height - (CGFloat(val / max) * height * 0.9) - height * 0.05
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
    }
}
