import SwiftUI
import WidgetKit

// MARK: - LargeWidgetView
// Active interface, IP address and favorite profiles, with their interface.

struct LargeWidgetView: View {
    let entry: NetworkStatusEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            WidgetHeader(entry: entry)
            WidgetConnection(entry: entry)
            if let data = entry.data {
                WidgetFavorites(profiles: data.favoriteProfiles ?? [], limit: 8) { profile in
                    Text(profile.name).frame(maxWidth: .infinity, alignment: .leading)
                    Text(profile.interfaceName).font(DashboardTheme.captionFont)
                    Text(profile.summary)
                        .font(DashboardTheme.dataFont)
                        .frame(width: 120, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
