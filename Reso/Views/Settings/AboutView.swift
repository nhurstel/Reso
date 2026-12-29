import SwiftUI

// MARK: - AboutView
// Fenêtre « À propos de Reso ». Le logo y identifie l'auteur, comme la charte le prévoit.

struct AboutView: View {
    static let windowID = "about"

    private static let links: [(title: String, address: String)] = [
        ("nhurstel.fr", "https://nhurstel.fr"),
        ("n.hurstel@proton.me", "mailto:n.hurstel@proton.me")
    ]

    private func info(_ key: String) -> String {
        Bundle.main.infoDictionary?[key] as? String ?? Measure.absent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Reso")
                    .font(DashboardTheme.titleFont)
                    .accessibilityAddTraits(.isHeader)
                Text("Gestion des profils réseau sur Mac")
                Text("Version \(info("CFBundleShortVersionString")), build \(info("CFBundleVersion"))").caption()
            }
            Rule()
            // « signature-petite » : hauteur de 36 à 95 px.
            Image("Signature")
                .resizable()
                .scaledToFit()
                .frame(height: 48)
                .accessibilityLabel("Nathan HURSTEL")
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Self.links, id: \.title) { link in
                    Button(link.title) {
                        if let url = URL(string: link.address) { NSWorkspace.shared.open(url) }
                    }
                    .buttonStyle(.textLink)
                }
            }
        }
        .padding(DashboardTheme.margin)
        .frame(width: 340, alignment: .leading)
        .appSurface()
    }
}

// MARK: - Preview

#Preview {
    AboutView()
}
