import Combine
import Foundation
import WidgetKit

// MARK: - WidgetPublisher
// Seul à écrire les données du widget. Auparavant, trois services relisaient et réécrivaient
// tout l'enregistrement, et chacun pouvait effacer la partie des autres.

@MainActor
final class WidgetPublisher {

    typealias Publish = @MainActor (WidgetData) -> Void

    private let publish: Publish
    private var last: WidgetData?
    private var cancellables = Set<AnyCancellable>()

    /// - Parameter delay: regroupe les changements simultanés.
    init(
        networkService: NetworkService,
        profileStore: ProfileStore,
        monitoringService: MonitoringService,
        delay: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(500),
        refresh: TimeInterval = WidgetData.refreshInterval,
        publish: @escaping Publish = WidgetPublisher.save
    ) {
        self.publish = publish

        // Sans confirmation régulière, le widget signalerait comme périmées des données toujours exactes.
        Timer.publish(every: refresh, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] in self?.confirm(at: $0) }
            .store(in: &cancellables)

        // Le débit change chaque seconde ; WidgetKit limite les rechargements, 30 s suffisent.
        // Supervision arrêtée : aucun débit, plutôt que le dernier connu.
        let samples = monitoringService.$samples60s
            .combineLatest(monitoringService.$isMonitoring) { samples, isMonitoring in isMonitoring ? samples : [] }
            .throttle(for: .seconds(30), scheduler: DispatchQueue.main, latest: true)
            .prepend([])

        networkService.$interfaces.dropFirst()
            .combineLatest(profileStore.$items, samples)
            .debounce(for: delay, scheduler: DispatchQueue.main)
            .sink { [weak self] interfaces, profiles, samples in
                self?.update(WidgetPublisher.content(
                    interface: NetworkService.suggested(in: interfaces),
                    favorites: profiles.filter(\.isFavorite),
                    samples: samples,
                    date: Date()))
            }
            .store(in: &cancellables)
    }

    private func update(_ data: WidgetData) {
        guard last?.hasSameContent(as: data) != true else { return }
        last = data
        publish(data)
    }

    /// Les données n'ont pas changé : seule leur heure est renouvelée.
    private func confirm(at date: Date) {
        guard var data = last else { return }
        data.lastUpdated = date
        last = data
        publish(data)
    }

    // MARK: - Contenu

    nonisolated static func content(
        interface: NetworkInterface?,
        favorites: [NetworkProfile],
        samples: [MonitoringSample],
        date: Date
    ) -> WidgetData {
        WidgetData(
            activeInterfaceName: interface?.displayName,
            activeIP: interface?.ipv4Address,
            ssid: interface?.ssid,
            isConnected: interface != nil,
            lastUpdated: date,
            throughputSamples: samples.suffix(30).filter(\.isReceived).map {
                .init(timestamp: $0.timestamp, bytesIn: $0.throughputIn, bytesOut: $0.throughputOut)
            },
            favoriteProfiles: favorites.map {
                .init(id: $0.id, name: $0.name, interfaceName: $0.interfaceDisplayName, summary: $0.summary)
            }
        )
    }

    static func save(_ data: WidgetData) {
        WidgetDataProvider.save(data)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
