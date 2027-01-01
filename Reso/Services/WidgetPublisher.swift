import Combine
import Foundation
import WidgetKit

// MARK: - WidgetPublisher
// The only writer of the widget data. Previously, three services read and rewrote
// the whole record, and each could erase the part of the others.

@MainActor
final class WidgetPublisher {

    typealias Publish = @MainActor (WidgetData) -> Void

    private let publish: Publish
    private var last: WidgetData?
    private var cancellables = Set<AnyCancellable>()

    /// - Parameter delay: groups simultaneous changes.
    init(
        networkService: NetworkService,
        profileStore: ProfileStore,
        monitoringService: MonitoringService,
        delay: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(500),
        refresh: TimeInterval = WidgetData.refreshInterval,
        publish: @escaping Publish = WidgetPublisher.save
    ) {
        self.publish = publish

        // Without regular confirmation, the widget would report accurate data as outdated.
        Timer.publish(every: refresh, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] in self?.confirm(at: $0) }
            .store(in: &cancellables)

        // Throughput changes every second; WidgetKit limits reloads, 30 s is enough.
        // Monitoring stopped: no throughput, rather than the last known one.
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

    /// The data has not changed: only its time is renewed.
    private func confirm(at date: Date) {
        guard var data = last else { return }
        data.lastUpdated = date
        last = data
        publish(data)
    }

    // MARK: - Content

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
