import SwiftUI

// MARK: - LocationPermissionNotice

/// Explique pourquoi le nom du réseau est illisible. Masqué une fois l'autorisation accordée.
struct LocationPermissionNotice: View {
    @EnvironmentObject private var permission: LocationPermissionService

    var body: some View {
        if permission.status != .authorized {
            VStack(alignment: .leading, spacing: 8) {
                StatusLabel(.alert, "Nom du réseau Wi-Fi inaccessible")
                Text("Depuis macOS 14, la lecture de ce nom nécessite l’autorisation de localisation. Reso n’utilise pas la position.")
                    .fixedSize(horizontal: false, vertical: true)
                Button(permission.status == .denied ? "Ouvrir Réglages Système…" : "Autoriser la localisation…") {
                    permission.request()
                }
                .buttonStyle(.framed)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
