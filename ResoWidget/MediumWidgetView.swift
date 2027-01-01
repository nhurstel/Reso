import SwiftUI
import WidgetKit

// MARK: - MediumWidgetView
// Active interface, IP address and throughput.

struct MediumWidgetView: View {
    let entry: NetworkStatusEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(entry: entry)
            HStack(alignment: .top, spacing: 16) {
                WidgetConnection(entry: entry)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let data = entry.data {
                    WidgetThroughput(samples: data.throughputSamples ?? [])
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
