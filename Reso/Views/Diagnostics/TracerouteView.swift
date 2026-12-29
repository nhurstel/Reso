import SwiftUI

// MARK: - TracerouteView
// Routeurs traversés vers un hôte, avec la latence de chacun.

struct TracerouteView: View {
    @ObservedObject var vm: DiagnosticViewModel
    @State private var showsRawOutput = false

    private static let numberColumn = Column(width: 38, alignment: .trailing)
    private static let nameColumn = Column()
    private static let addressColumn = Column(width: 130)
    private static let lineColumn = Column(width: 130)
    private static let latencyColumn = Column(width: 84, alignment: .trailing)

    var body: some View {
        DiagnosticPage(summary: "Chemin réseau vers un hôte : routeurs intermédiaires et latence de chacun.") {
            TextInput(
                label: "Nom d’hôte ou adresse IP", text: $vm.tracerouteHost, example: "example.com",
                error: vm.tracerouteError, isData: true, onSubmit: vm.startTraceroute)
            Stepper("Sauts au maximum : \(vm.tracerouteMaxHops)", value: $vm.tracerouteMaxHops, in: 5...64)
                .fixedSize()
                .help("De 5 à 64 sauts. Par défaut : 30.")
            RunButton(
                title: "Lancer le traceroute", stopTitle: "Arrêter le traceroute", isRunning: vm.isTracing,
                isDisabled: vm.tracerouteHost.isBlank, start: vm.startTraceroute, stop: vm.stopTraceroute)
        } result: {
            if vm.tracerouteOutput.isEmpty && vm.tracerouteHops.isEmpty {
                EmptyState(
                    message: vm.isTracing ? "Traceroute en cours" : "Aucune mesure",
                    detail: vm.isTracing ? nil : "Saisir un hôte, puis lancer le traceroute.")
            } else {
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        TabLinks(
                            label: "Présentation du résultat", options: [false, true],
                            selection: $showsRawOutput, title: { $0 ? "Sortie de la commande" : "Tableau" })
                        Spacer()
                        Text("Sauts : \(vm.tracerouteHops.count)").monospacedDigit()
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

    // MARK: - Tableau

    private var table: some View {
        // Échelle commune à toutes les lignes, pour comparer les sauts entre eux.
        let scale = max(vm.tracerouteHops.compactMap(\.averageLatency).max() ?? 0, 1)
        return VStack(spacing: 0) {
            TableHeader {
                Text("Saut").column(Self.numberColumn)
                Text("Équipement").column(Self.nameColumn)
                Text("Adresse IP").column(Self.addressColumn)
                Text("Latence").column(Self.lineColumn)
                Text("Moyenne").column(Self.latencyColumn)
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
                StatusLabel(.empty, "Aucune réponse").column(Self.nameColumn)
            } else {
                Text(hop.hostname ?? Measure.absent).textSelection(.enabled).column(Self.nameColumn)
            }
            MonoText(hop.ip ?? Measure.absent).column(Self.addressColumn)
            Group {
                if let latency = hop.averageLatency {
                    ProgressLine(label: "Latence", value: latency / scale)
                } else {
                    Text("")
                }
            }
            .column(Self.lineColumn)
            Text(hop.latencyDisplay).monospacedDigit().column(Self.latencyColumn)
        }
        .modifier(RowStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Saut \(hop.number)")
        .accessibilityValue(hop.isTimeout ? "Aucune réponse" : "\(hop.displayName), \(hop.latencyDisplay)")
    }
}

// MARK: - Preview

#Preview {
    TracerouteView(vm: DiagnosticViewModel())
        .appSurface()
        .frame(width: 780, height: 500)
}
