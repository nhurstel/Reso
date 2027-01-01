import XCTest
@testable import Reso

// MARK: - Wi-Fi state

final class WiFiStateTests: XCTestCase {

    private func wifi(ssid: String?, link: Bool, active: Bool = true) -> NetworkInterface {
        var interface = NetworkInterface.mockWifi
        interface.ssid = ssid
        interface.isLinkActive = link
        interface.isActive = active
        return interface
    }

    func testNoWiFiInterfaceMeansNoState() {
        XCTAssertNil(WiFiState(interfaces: []))
        XCTAssertNil(WiFiState(interfaces: [.mockEthernet]))
    }

    func testConnected() {
        XCTAssertEqual(WiFiState(interfaces: [wifi(ssid: "Office", link: true)]), .connected("Office"))
    }

    /// Losing the IP address is not disconnecting: it happens while a profile is applied.
    func testLosingTheAddressIsNotADisconnection() {
        XCTAssertEqual(WiFiState(interfaces: [wifi(ssid: "Office", link: true, active: false)]), .connected("Office"))
    }

    /// Without location access, macOS hides the network name.
    func testHiddenNameIsNotADisconnection() {
        XCTAssertEqual(WiFiState(interfaces: [wifi(ssid: nil, link: true)]), .hidden)
        XCTAssertEqual(WiFiState(interfaces: [wifi(ssid: nil, link: false)]), .disconnected)
    }

    // MARK: - Transitions

    /// Already on a network when Reso opens: same result as joining it just after.
    func testNetworkFoundAtLaunchTriggersOnce() {
        var detector = WiFiTransitionDetector()
        XCTAssertEqual(detector.transition(to: .connected("Office")), .connected("Office"))
        XCTAssertNil(detector.transition(to: .connected("Office")))
    }

    /// Nothing was disconnected: Wi-Fi was simply off.
    func testMissingNetworkAtLaunchIsNotADisconnection() {
        var detector = WiFiTransitionDetector()
        XCTAssertNil(detector.transition(to: .disconnected))
        XCTAssertEqual(detector.transition(to: .connected("Office")), .connected("Office"))
    }

    func testRealChangesTrigger() {
        var detector = WiFiTransitionDetector()
        _ = detector.transition(to: .connected("Office"))
        XCTAssertEqual(detector.transition(to: .disconnected), .disconnected)
        XCTAssertNil(detector.transition(to: .disconnected))
        XCTAssertEqual(detector.transition(to: .connected("Home")), .connected("Home"))
    }

    func testMissingInformationIsIgnored() {
        var detector = WiFiTransitionDetector()
        XCTAssertNil(detector.transition(to: nil))
        _ = detector.transition(to: .connected("Office"))
        XCTAssertNil(detector.transition(to: .hidden))
        XCTAssertNil(detector.transition(to: nil))
        XCTAssertNil(detector.transition(to: .connected("Office")))
        XCTAssertEqual(detector.transition(to: .connected("Home")), .connected("Home"))
    }
}

// MARK: - AutoSwitch from end to end (simulated executor)

final class AutoSwitchBehaviorTests: XCTestCase {

    private final class Air: @unchecked Sendable {
        private let lock = NSLock()
        private var interface: NetworkInterface
        init(_ ssid: String?) { interface = Self.wifi(ssid) }
        func configure(_ configuration: ServiceConfiguration) {
            lock.lock(); interface.configuration = configuration; lock.unlock()
        }
        static func wifi(_ ssid: String?) -> NetworkInterface {
            var wifi = NetworkInterface.mockWifi
            wifi.ssid = ssid
            wifi.isLinkActive = ssid != nil
            return wifi
        }
        func join(_ ssid: String?) { lock.lock(); interface = Self.wifi(ssid); lock.unlock() }
        func read() -> [NetworkInterface] { lock.lock(); defer { lock.unlock() }; return [interface] }
    }

    @MainActor
    private final class Bench {
        let air: Air
        let network: NetworkService
        let executor = MockNetworkSetupExecutor()
        let history = HistoryStore(storage: .ephemeral())
        let service: AutoSwitchService
        let defaults: UserDefaults
        private let suite = "ResoTests-\(UUID().uuidString)"

        init(ssid: String?, cooldown: Int, profiles: [String: String]) {
            let air = Air(ssid)
            self.air = air
            network = NetworkService.simulated { air.read() }
            defaults = UserDefaults(suiteName: suite) ?? .standard
            defaults.set(cooldown, forKey: AppSettings.autoSwitchCooldownKey)
            let store = ProfileStore(storage: .ephemeral())
            for (name, ssid) in profiles {
                var profile = NetworkProfile(name: name, interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
                profile.isAutoSwitchEnabled = true
                profile.autoSwitchSSIDs = [ssid]
                store.add(profile)
            }
            service = AutoSwitchService(
                networkService: network, profileStore: store, defaults: defaults, notifier: .silent)
            service.configure(applier: .test(executor), historyStore: history)
        }

        func join(_ ssid: String?) async {
            air.join(ssid)
            await network.reload()
            try? await Task.sleep(for: .milliseconds(80))
        }

        var applied: [String] { service.recentEvents.reversed().map(\.profileName) }

        func cleanUp() { defaults.removePersistentDomain(forName: suite) }
    }

    /// The result used to depend on which came first: Reso or the Wi-Fi connection.
    @MainActor
    func testLaunchOrderDoesNotChangeTheResult() async {
        for first in ["Office", nil] {
            let bench = Bench(ssid: first, cooldown: 60, profiles: ["P-Office": "Office"])
            defer { bench.cleanUp() }
            await bench.join(first)
            await bench.join("Office")
            XCTAssertEqual(bench.applied, ["P-Office"], "first state: \(first ?? "none")")
        }
    }

    /// Opening Reso again must neither ask for the password nor send a notification for nothing.
    @MainActor
    func testActiveProfileIsNotAppliedAgain() async throws {
        let bench = Bench(ssid: "Office", cooldown: 60, profiles: ["P-Office": "Office"])
        defer { bench.cleanUp() }
        let profile = try XCTUnwrap(bench.service.findMatchingProfile(for: "Office"))
        bench.history.record(profile: profile, success: true)
        bench.air.configure(profile.configuration)
        await bench.network.reload()
        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(bench.applied, [])
        XCTAssertFalse(bench.executor.hasCommand("-setdhcp"))
    }

    @MainActor
    func testJoiningANetworkAppliesItsProfile() async {
        let bench = Bench(ssid: "Office", cooldown: 60, profiles: ["P-Home": "Home"])
        defer { bench.cleanUp() }
        await bench.join("Office")
        await bench.join("Home")
        XCTAssertEqual(bench.applied, ["P-Home"])
        XCTAssertEqual(bench.history.snapshots.map(\.success), [true])
    }

    @MainActor
    func testDisconnectionProfileIsAppliedOnce() async {
        let bench = Bench(ssid: "Office", cooldown: 60, profiles: ["P-Offline": "(disconnected)"])
        defer { bench.cleanUp() }
        await bench.join("Office")
        await bench.join(nil)
        await bench.join(nil)
        XCTAssertEqual(bench.applied, ["P-Offline"])
    }

    /// Quick return to a network: the profile is applied at the end of the delay, not forgotten.
    @MainActor
    func testCooldownPostponesInsteadOfForgetting() async {
        let bench = Bench(ssid: "Other", cooldown: 1, profiles: ["P-A": "A", "P-B": "B"])
        defer { bench.cleanUp() }
        await bench.join("Other")
        await bench.join("A")
        await bench.join("B")
        await bench.join("A")
        XCTAssertEqual(bench.applied, ["P-A", "P-B"])
        try? await Task.sleep(for: .milliseconds(1_200))
        XCTAssertEqual(bench.applied, ["P-A", "P-B", "P-A"])
    }

    @MainActor
    func testDisabledServiceDoesNotReplayOldChanges() async {
        let bench = Bench(ssid: "Office", cooldown: 60, profiles: ["P-Home": "Home"])
        defer { bench.cleanUp() }
        await bench.join("Office")
        bench.service.isEnabled = false
        await bench.join("Home")
        bench.service.isEnabled = true
        await bench.join("Home")
        XCTAssertEqual(bench.applied, [])
    }

    /// A pending change replaced by a more recent one is neither applied nor counted as a failure.
    @MainActor
    func testReplacedSwitchIsNotRecordedAsFailure() async {
        let bench = Bench(ssid: "Other", cooldown: 60, profiles: ["P-A": "A", "P-B": "B", "P-C": "C"])
        defer { bench.cleanUp() }
        bench.executor.delay = .milliseconds(300)
        await bench.join("Other")
        await bench.join("A")
        await bench.join("B")
        await bench.join("C")
        try? await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(bench.applied, ["P-A", "P-C"])
        XCTAssertEqual(bench.history.snapshots.map(\.success), [true, true])
    }
}
