import SwiftUI
import WidgetKit

// MARK: - Header

struct WidgetHeader: View {
    let entry: NetworkStatusEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Reso").bold()
            Spacer(minLength: 8)
            if entry.isStale {
                StatusLabel(.stale, String(localized: "Outdated"))
            } else if let date = entry.data?.lastUpdated {
                Text("Updated: \(Measure.time(date))").caption()
            }
        }
        .lineLimit(1)
    }
}

private extension View {
    func caption() -> some View {
        font(DashboardTheme.captionFont).foregroundStyle(DashboardTheme.secondary)
    }
}

// MARK: - Connection

struct WidgetConnection: View {
    let entry: NetworkStatusEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let data = entry.data {
                if let name = data.activeInterfaceName {
                    StatusLabel(entry.isStale ? .stale : .normal, name).bold()
                    if let ip = data.activeIP { Text(ip).font(DashboardTheme.dataFont) }
                    if let ssid = data.ssid { Text(ssid).caption() }
                } else {
                    StatusLabel(entry.isStale ? .stale : .alert, String(localized: "No interface"))
                }
                if entry.isStale { Text("Updated \(Measure.tableDate(data.lastUpdated))").caption().lineLimit(2) }
            } else {
                StatusLabel(.empty, String(localized: "No data"))
                Text("Open Reso.").caption()
            }
        }
        .lineLimit(1)
    }
}

// MARK: - Favorite profiles

/// Name and address of the first favorite profiles, under a thick rule.
struct WidgetFavorites<Row: View>: View {
    let profiles: [WidgetData.FavoriteProfileInfo]
    let limit: Int
    @ViewBuilder let row: (WidgetData.FavoriteProfileInfo) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Favorite profiles").bold().padding(.bottom, 5)
            Rectangle().fill(.foreground).frame(height: DashboardTheme.Stroke.strong)
            ForEach(profiles.prefix(limit)) { profile in
                HStack(alignment: .firstTextBaseline, spacing: 10) { row(profile) }
                    .padding(.vertical, 5)
                Rectangle().fill(DashboardTheme.separation).frame(height: DashboardTheme.Stroke.normal)
            }
            if profiles.isEmpty { Text("No favorite profile").padding(.top, 8) }
        }
        .lineLimit(1)
    }
}
