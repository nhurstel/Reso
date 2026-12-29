import SwiftUI

// MARK: - AboutView
// Fenêtre « À propos de Reso ». Le logo y identifie l'auteur, comme la charte le prévoit.

struct AboutView: View {
    static let windowID = "about"

    private static let repository = URL(string: "https://github.com/nhurstel/Reso")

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
            if let repository = Self.repository {
                Button("Code source sur GitHub") { NSWorkspace.shared.open(repository) }
                    .buttonStyle(.textLink)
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
