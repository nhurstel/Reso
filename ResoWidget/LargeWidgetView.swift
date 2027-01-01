import SwiftUI
import WidgetKit

// MARK: - LargeWidgetView
// Active interface, IP address, throughput and favorite profiles.

struct LargeWidgetView: View {
    let entry: NetworkStatusEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            MediumWidgetView(entry: entry).fixedSize(horizontal: false, vertical: true)
            if entry.data != nil { favorites }
            Spacer(minLength: 0)
        }
    }

    private var favorites: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Favorite profiles").bold().padding(.bottom, 5)
            Rectangle().fill(.foreground).frame(height: DashboardTheme.Stroke.strong)
            if let profiles = entry.data?.favoriteProfiles, !profiles.isEmpty {
                ForEach(profiles.prefix(4)) { profile in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(profile.name).frame(maxWidth: .infinity, alignment: .leading)
                        Text(profile.interfaceName).font(DashboardTheme.captionFont)
                        Text(profile.summary)
                            .font(DashboardTheme.dataFont)
                            .frame(width: 120, alignment: .leading)
                    }
                    .lineLimit(1)
                    .padding(.vertical, 5)
                    Rectangle().fill(DashboardTheme.separation).frame(height: DashboardTheme.Stroke.normal)
                }
            } else {
                Text("No favorite profile").padding(.top, 8)
            }
        }
    }
}
