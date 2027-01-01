import XCTest
@testable import Reso

// MARK: - NetworkState
// Dictionaries in the real SCDynamicStore format, with fictional addresses.

final class NetworkStateTests: XCTestCase {

    /// Wi-Fi with DHCP (primary), Ethernet with a fixed IP address and manual DNS, unplugged adapter.
    private let store: [String: Any] = [
        "Setup:/Network/Service/WIFI/Interface": ["DeviceName": "en0", "UserDefinedName": "Wi-Fi"],
        "Setup:/Network/Service/WIFI/IPv4": ["ConfigMethod": "DHCP"],
        "State:/Network/Service/WIFI/IPv4": ["InterfaceName": "en0", "Router": "192.168.1.1", "Addresses": ["192.168.1.42"]],
        "State:/Network/Service/WIFI/DNS": ["ServerAddresses": ["192.168.1.1"]],
        "State:/Network/Interface/en0/Link": ["Active": true],

        "Setup:/Network/Service/ETH/Interface": ["DeviceName": "en5", "UserDefinedName": "Ethernet"],
        "Setup:/Network/Service/ETH/IPv4": ["ConfigMethod": "Manual", "Addresses": ["10.0.0.5"], "Router": "10.0.0.1"],
        "Setup:/Network/Service/ETH/DNS": ["ServerAddresses": ["9.9.9.9", "2620:fe::fe"]],
        "State:/Network/Service/ETH/IPv4": ["InterfaceName": "en5", "Router": "10.0.0.1", "Addresses": ["10.0.0.5"]],
        "State:/Network/Interface/en5/Link": ["Active": true],

        "Setup:/Network/Service/USB/Interface": ["DeviceName": "en7", "UserDefinedName": "USB LAN"],
        "Setup:/Network/Service/USB/IPv4": ["ConfigMethod": "Manual", "Addresses": ["172.16.0.9"]],
        "State:/Network/Interface/en7/Link": ["Active": false],

        "State:/Network/Global/IPv4": ["PrimaryInterface": "en0", "PrimaryService": "WIFI", "Router": "192.168.1.1"],
        "State:/Network/Global/DNS": ["ServerAddresses": ["192.168.1.1"]],
    ]

    /// The gateway used to be looked up under `Interface/en0/IPv4`, where it is never published.
    func testGatewayComesFromTheNetworkService() {
        let state = NetworkState(store: store)
        XCTAssertEqual(state.details(for: "en0").gateway, "192.168.1.1")
        XCTAssertEqual(state.details(for: "en5").gateway, "10.0.0.1")
    }

    func testManualDNSWinsOverDHCP() {
        var modified = store
        modified["Setup:/Network/Service/WIFI/DNS"] = ["ServerAddresses": ["1.1.1.1"]]
        let details = NetworkState(store: modified).details(for: "en0")
        XCTAssertEqual(details.dns, ["1.1.1.1"])
        XCTAssertEqual(details.configuredDNS, ["1.1.1.1"])
    }

    func testDHCPServersAreNotReportedAsConfigured() {
        let details = NetworkState(store: store).details(for: "en0")
        XCTAssertEqual(details.dns, ["192.168.1.1"])
        XCTAssertEqual(details.configuredDNS, [])
    }

    /// The global DNS is that of the primary interface: showing it elsewhere would be wrong.
    func testGlobalDNSIsOnlyUsedForThePrimaryInterface() {
        var modified = store
        modified["State:/Network/Service/WIFI/DNS"] = nil
        modified["Setup:/Network/Service/ETH/DNS"] = nil
        let state = NetworkState(store: modified)
        XCTAssertEqual(state.details(for: "en0").dns, ["192.168.1.1"])
        XCTAssertEqual(state.details(for: "en5").dns, [])
    }

    func testAddressingMethod() {
        let state = NetworkState(store: store)
        XCTAssertEqual(state.details(for: "en0").ipv4Method, .dhcp)
        XCTAssertEqual(state.details(for: "en5").ipv4Method, .manual)
        XCTAssertNil(state.details(for: "en42").ipv4Method)
    }

    func testLinkAndDefaultRoute() {
        let state = NetworkState(store: store)
        XCTAssertEqual(state.details(for: "en0").isLinkActive, true)
        XCTAssertEqual(state.details(for: "en7").isLinkActive, false)
        XCTAssertNil(state.details(for: "utun3").isLinkActive)
        XCTAssertTrue(state.details(for: "en0").hasDefaultRoute)
        XCTAssertFalse(state.details(for: "en5").hasDefaultRoute)
    }

    /// Two services on the same card: the one with the address describes the interface.
    func testActiveServiceWinsWhenAnInterfaceHasSeveral() {
        var modified = store
        modified["Setup:/Network/Service/AAA/Interface"] = ["DeviceName": "en5", "UserDefinedName": "Old"]
        modified["Setup:/Network/Service/AAA/IPv4"] = ["ConfigMethod": "DHCP"]
        let details = NetworkState(store: modified).details(for: "en5")
        XCTAssertEqual(details.ipv4Method, .manual)
        XCTAssertEqual(details.gateway, "10.0.0.1")
    }

    func testEmptyStore() {
        XCTAssertEqual(NetworkState(store: [:]).details(for: "en0"), NetworkState.Details())
    }
}

// MARK: - NetworkService

final class NetworkServiceTests: XCTestCase {

    @MainActor
    func testReloadSuggestsTheInterfaceWithTheDefaultRoute() async {
        let service = NetworkService.simulated {
            var ethernet = NetworkInterface.mockEthernet
            ethernet.isActive = true
            ethernet.hasDefaultRoute = true
            return [.mockWifi, ethernet]
        }
        await service.reload()
        XCTAssertEqual(service.interfaces.map(\.bsdName), ["en0", "en1"])
        XCTAssertEqual(service.suggestedInterface?.bsdName, "en1")
        XCTAssertFalse(service.isRefreshing)
    }

    @MainActor
    func testSuggestionFallsBackToTheFirstActiveInterface() async {
        let service = NetworkService.simulated { [.mockEthernet, .mockWifi] }
        await service.reload()
        XCTAssertEqual(service.suggestedInterface?.bsdName, "en0")
    }
}

final class NetworkStateObserverTests: XCTestCase {

    private final class Token: Sendable {}

    /// Called from C: released too early, the app crashes; never released, it leaks.
    func testCallbackLivesExactlyAsLongAsTheObserver() {
        weak var token: Token?
        var observer: NetworkStateObserver?
        do {
            let captured = Token()
            token = captured
            observer = NetworkStateObserver { withExtendedLifetime(captured) {} }
        }
        XCTAssertNotNil(observer)
        XCTAssertNotNil(token)
        observer = nil
        for _ in 0..<100 where token != nil { usleep(10_000) }
        XCTAssertNil(token)
    }
}

extension NetworkService {
    /// Service that neither reads the machine nor observes the system.
    @MainActor
    static func simulated(_ read: @escaping @Sendable () -> [NetworkInterface] = { [] }) -> NetworkService {
        NetworkService(observesSystem: false, read: read)
    }
}
