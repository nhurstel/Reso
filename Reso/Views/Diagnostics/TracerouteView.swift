import SwiftUI

// MARK: - TracerouteView
// Routers crossed on the way to a host, with the latency of each.

struct TracerouteView: View {
    @ObservedObject var vm: DiagnosticViewModel
    @State private var showsRawOutput = false

    private static let numberColumn = Column(width: 38, alignment: .trailing)
    private static let nameColumn = Column()
    private static let addressColumn = Column(width: 130)
    private static let lineColumn = Column(width: 130)
    private static let latencyColumn = Column(width: 84, alignment: .trailing)

    var body: some View {
        DiagnosticPage(summary: String(localized: "Network path to a host: intermediate routers and the latency of each.")) {
            TextInput(
                label: String(localized: "Host name or IP address"), text: $vm.tracerouteHost, example: "example.com",
                error: vm.tracerouteError, isData: true, onSubmit: vm.startTraceroute)
            Stepper("Maximum hops: \(vm.tracerouteMaxHops)", value: $vm.tracerouteMaxHops, in: 5...64)
                .fixedSize()
                .help("From 5 to 64 hops")
            RunButton(
                title: String(localized: "Traceroute"), stopTitle: String(localized: "Stop"), isRunning: vm.isTracing,
                isDisabled: vm.tracerouteHost.isBlank, start: vm.startTraceroute, stop: vm.stopTraceroute)
        } result: {
            if vm.tracerouteOutput.isEmpty && vm.tracerouteHops.isEmpty {
                EmptyState(
                    message: vm.isTracing ? String(localized: "Traceroute in progress") : String(localized: "No measurement"),
                    detail: vm.isTracing ? nil : String(localized: "Enter a host, then start the traceroute."))
            } else {
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        TabLinks(
                            label: String(localized: "Result view"), options: [false, true],
                            selection: $showsRawOutput, title: { $0 ? String(localized: "Command output") : String(localized: "Table") })
                        Spacer()
                        Text("Hops: \(vm.tracerouteHops.count)").monospacedDigit()
                    }
                    .padding(.horizontal, DashboardTheme.margin)
                    .padding(.vertical, 10)
                    if showsRawOutput {
                        Rule()
                        CommandOutput(lines: vm.tracerouteOutput)
                    } else {
                        table
                    }
                }
            }
        }
    }

    // MARK: - Table

    private var table: some View {
        // Scale shared by all the rows, to compare the hops.
        let scale = max(vm.tracerouteHops.compactMap(\.averageLatency).max() ?? 0, 1)
        return VStack(spacing: 0) {
            TableHeader {
                Text("Hop").column(Self.numberColumn)
                Text("Device").column(Self.nameColumn)
                Text("IP address").column(Self.addressColumn)
                Text("Latency").column(Self.lineColumn)
                Text("Average").column(Self.latencyColumn)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(vm.tracerouteHops) { row($0, scale: scale) }
                }
            }
        }
    }

    private func row(_ hop: TracerouteHop, scale: Double) -> some View {
        HStack(spacing: 12) {
            Text("\(hop.number)").monospacedDigit().column(Self.numberColumn)
            if hop.isTimeout {
                StatusLabel(.empty, String(localized: "No response")).column(Self.nameColumn)
            } else {
                Text(hop.hostname ?? Measure.absent).textSelection(.enabled).column(Self.nameColumn)
            }
            MonoText(hop.ip ?? Measure.absent).column(Self.addressColumn)
            Group {
                if let latency = hop.averageLatency {
                    ProgressLine(label: String(localized: "Latency"), value: latency / scale)
                } else {
                    Text("")
                }
            }
            .column(Self.lineColumn)
            Text(hop.latencyDisplay).monospacedDigit().column(Self.latencyColumn)
        }
        .modifier(RowStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hop \(hop.number)")
        .accessibilityValue(hop.isTimeout ? "No response" : "\(hop.displayName), \(hop.latencyDisplay)")
    }
}

// MARK: - Preview

#Preview {
    TracerouteView(vm: DiagnosticViewModel())
        .appSurface()
        .frame(width: 780, height: 500)
}
