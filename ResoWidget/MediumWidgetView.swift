import SwiftUI
import WidgetKit

// MARK: - MediumWidgetView
// Active interface, IP address and favorite profiles.

struct MediumWidgetView: View {
    let entry: NetworkStatusEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(entry: entry)
            HStack(alignment: .top, spacing: 16) {
                WidgetConnection(entry: entry)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let data = entry.data {
                    WidgetFavorites(profiles: data.favoriteProfiles ?? [], limit: 3) { profile in
                        Text(profile.name).frame(maxWidth: .infinity, alignment: .leading)
                        Text(profile.summary).font(DashboardTheme.captionFont).layoutPriority(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
