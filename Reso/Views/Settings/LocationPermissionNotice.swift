import SwiftUI

// MARK: - LocationPermissionNotice

/// Explique pourquoi AutoSwitch ne voit pas le nom du réseau. Masqué une fois l'autorisation accordée.
struct LocationPermissionNotice: View {
    @EnvironmentObject private var permission: LocationPermissionService

    var body: some View {
        if permission.status != .authorized {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "location.slash")
                    .foregroundStyle(DashboardTheme.warning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("AutoSwitch ne peut pas lire le nom du réseau Wi-Fi")
                        .font(.callout.bold())
                        .foregroundStyle(DashboardTheme.textPrimary)
                    Text("Depuis macOS 14, le nom du réseau n'est visible qu'avec l'autorisation de localisation. Reso n'utilise pas votre position.")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textSecondary)
                    Button(permission.status == .denied ? "Ouvrir les Réglages…" : "Autoriser…") {
                        permission.request()
                    }
                    .buttonStyle(DashboardSecondaryButtonStyle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
