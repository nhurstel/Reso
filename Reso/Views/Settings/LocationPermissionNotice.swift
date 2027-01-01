import SwiftUI

// MARK: - LocationPermissionNotice

/// Explains why the network name cannot be read. Hidden once access is granted.
struct LocationPermissionNotice: View {
    @EnvironmentObject private var permission: LocationPermissionService

    var body: some View {
        if permission.status != .authorized {
            VStack(alignment: .leading, spacing: 8) {
                StatusLabel(.alert, String(localized: "Wi-Fi network name unavailable"))
                Text("Since macOS 14, reading this name requires location access. Reso does not use the location.")
                    .fixedSize(horizontal: false, vertical: true)
                Button(permission.status == .denied ? "Open System Settings…" : "Allow Location Access…") {
                    permission.request()
                }
                .buttonStyle(.framed)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
