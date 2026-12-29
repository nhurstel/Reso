import XCTest
@testable import Reso

final class WidgetPublisherTests: XCTestCase {

    private func favorite(_ name: String, ip: String? = nil) -> NetworkProfile {
        var profile = NetworkProfile(name: name, interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        profile.isFavorite = true
        if let ip {
            profile.ipMode = .staticIP
            profile.ipAddress = ip
        }
        return profile
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "condition jamais atteinte")
    }

    // MARK: - Contenu

    func testContentCombinesInterfaceFavoritesAndThroughput() {
        let sample = MonitoringSample(
            timestamp: Date(), bytesIn: 0, bytesOut: 0, throughputIn: 12, throughputOut: 34,
            latency: nil, jitter: nil, packetLoss: 0, dnsResolutionTime: nil)
        let data = WidgetPublisher.content(
            interface: .mockWifi,
            favorites: [favorite("Bureau", ip: "10.0.0.5"), favorite("Maison")],
            samples: [sample], date: Date())
        XCTAssertTrue(data.isConnected)
        XCTAssertEqual(data.activeIP, "192.168.1.42")
        XCTAssertEqual(data.activeInterfaceName, "Wi-Fi")
        XCTAssertEqual(data.favoriteProfiles?.map(\.interfaceName), ["Wi-Fi", "Wi-Fi"])
        XCTAssertEqual(data.favoriteProfiles?.map(\.summary), ["10.0.0.5", "DHCP"])
        XCTAssertEqual(data.throughputSamples?.map(\.bytesIn), [12])
    }

    func testContentWithoutConnection() {
        let data = WidgetPublisher.content(interface: nil, favorites: [], samples: [], date: Date())
        XCTAssertFalse(data.isConnected)
        XCTAssertNil(data.activeIP)
    }

    // MARK: - Publication

    /// Chaque service réécrivait tout l'enregistrement et effaçait les favoris de l'autre.
    @MainActor
    func testNetworkRefreshKeepsFavorites() async {
        let network = NetworkService.simulated { [.mockWifi] }
        let store = ProfileStore(storage: .ephemeral())
        store.add(favorite("Bureau"))
        var published: [WidgetData] = []
        let publisher = WidgetPublisher(
            networkService: network, profileStore: store, monitoringService: MonitoringService(),
            delay: .milliseconds(10)) { published.append($0) }

        await network.reload()
        await waitUntil { published.last?.isConnected == true }
        XCTAssertEqual(published.last?.favoriteProfiles?.map(\.name), ["Bureau"])

        store.add(favorite("Maison"))
        await waitUntil { published.last?.favoriteProfiles?.count == 2 }
        XCTAssertEqual(published.last?.activeIP, "192.168.1.42")
        withExtendedLifetime(publisher) {}
    }

    /// Sans cette confirmation, le widget signalerait comme périmées des données toujours exactes.
    @MainActor
    func testUnchangedContentIsConfirmedRegularly() async {
        let network = NetworkService.simulated { [.mockWifi] }
        var published: [WidgetData] = []
        let publisher = WidgetPublisher(
            networkService: network, profileStore: ProfileStore(storage: .ephemeral()),
            monitoringService: MonitoringService(), delay: .milliseconds(10), refresh: 0.1) { published.append($0) }
        await network.reload()
        await waitUntil { published.count >= 3 }
        XCTAssertEqual(published[1].activeIP, published[2].activeIP)
        XCTAssertGreaterThan(published[2].lastUpdated, published[1].lastUpdated)
        withExtendedLifetime(publisher) {}
    }

    func testDataIsStaleAfterThreeMissedConfirmations() {
        let date = Date()
        let data = WidgetPublisher.content(interface: .mockWifi, favorites: [], samples: [], date: date)
        XCTAssertEqual(data.staleDate, date.addingTimeInterval(45 * 60))
    }

    /// WidgetKit limite le nombre de rechargements : ne rien envoyer si rien n'a changé.
    @MainActor
    func testUnchangedContentIsNotPublishedAgain() async {
        let network = NetworkService.simulated { [.mockWifi] }
        var count = 0
        let publisher = WidgetPublisher(
            networkService: network, profileStore: ProfileStore(storage: .ephemeral()),
            monitoringService: MonitoringService(), delay: .milliseconds(10)) { _ in count += 1 }
        await network.reload()
        await waitUntil { count == 1 }
        await network.reload()
        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(count, 1)
        withExtendedLifetime(publisher) {}
    }
}
