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
        publish: @escaping Publish = WidgetPublisher.save
    ) {
        self.publish = publish

        // Le débit change chaque seconde ; WidgetKit limite les rechargements, 30 s suffisent.
        let samples = monitoringService.$samples60s
            .throttle(for: .seconds(30), scheduler: DispatchQueue.main, latest: true)
            .prepend([])

        networkService.$interfaces.dropFirst()
            .combineLatest(profileStore.$items, samples)
            .debounce(for: delay, scheduler: DispatchQueue.main)
            .sink { [weak self] interfaces, profiles, samples in
                self?.update(WidgetPublisher.content(
                    interface: NetworkService.primary(in: interfaces),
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
            interfaceType: interface.map {
                switch $0.type {
                case .wifi:     return "wifi"
                case .ethernet: return "ethernet"
                default:        return "other"
                }
            },
            ssid: interface?.ssid,
            isConnected: interface != nil,
            lastUpdated: date,
            throughputSamples: samples.suffix(30).map {
                .init(timestamp: $0.timestamp, bytesIn: $0.throughputIn, bytesOut: $0.throughputOut)
            },
            favoriteProfiles: favorites.map {
                .init(id: $0.id, name: $0.name, icon: $0.icon, colorName: $0.color,
                      interfaceName: $0.interfaceName, summary: $0.summary)
            }
        )
    }

    static func save(_ data: WidgetData) {
        WidgetDataProvider.save(data)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
