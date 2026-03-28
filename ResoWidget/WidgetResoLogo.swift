import SwiftUI

/// Logo Reso pour les widgets — trois cercles concentriques
struct WidgetResoLogo: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(hex: "#FF9A76"))
                .frame(width: size, height: size)
            Circle()
                .fill(Color(hex: "#FFDBC1"))
                .frame(width: size * 0.6, height: size * 0.6)
            Circle()
                .fill(Color(hex: "#2B2024"))
                .frame(width: size * 0.28, height: size * 0.28)
        }
    }
}
