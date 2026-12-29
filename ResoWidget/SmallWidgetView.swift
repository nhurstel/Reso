import SwiftUI
import WidgetKit

// MARK: - SmallWidgetView
// Interface active et adresse IP.

struct SmallWidgetView: View {
    let entry: NetworkStatusEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(entry: entry)
            Spacer(minLength: 8)
            WidgetConnection(entry: entry)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
