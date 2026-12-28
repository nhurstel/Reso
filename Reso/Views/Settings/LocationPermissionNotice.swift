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
                    Text("Nom du réseau Wi-Fi inaccessible")
                        .font(.callout.bold())
                        .foregroundStyle(DashboardTheme.textPrimary)
                    Text("Depuis macOS 14, la lecture de ce nom par AutoSwitch nécessite l’autorisation de localisation. La position n’est pas utilisée.")
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textSecondary)
                    Button(permission.status == .denied ? "Ouvrir Réglages Système…" : "Autoriser…") {
                        permission.request()
                    }
                    .buttonStyle(DashboardSecondaryButtonStyle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
