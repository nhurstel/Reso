import XCTest
@testable import Reso

// MARK: - État Wi-Fi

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
        XCTAssertEqual(WiFiState(interfaces: [wifi(ssid: "Bureau", link: true)]), .connected("Bureau"))
    }

    /// Perdre son IP n'est pas se déconnecter : cela arrive pendant l'application d'un profil.
    func testLosingTheAddressIsNotADisconnection() {
        XCTAssertEqual(WiFiState(interfaces: [wifi(ssid: "Bureau", link: true, active: false)]), .connected("Bureau"))
    }

    /// Sans autorisation de localisation, macOS masque le nom du réseau.
    func testHiddenNameIsNotADisconnection() {
        XCTAssertEqual(WiFiState(interfaces: [wifi(ssid: nil, link: true)]), .hidden)
        XCTAssertEqual(WiFiState(interfaces: [wifi(ssid: nil, link: false)]), .disconnected)
    }

    // MARK: - Transitions

    func testFirstStateNeverTriggers() {
        var detector = WiFiTransitionDetector()
        XCTAssertNil(detector.transition(to: .connected("Bureau")))
        XCTAssertNil(detector.transition(to: .connected("Bureau")))
    }

    func testRealChangesTrigger() {
        var detector = WiFiTransitionDetector()
        _ = detector.transition(to: .connected("Bureau"))
        XCTAssertEqual(detector.transition(to: .disconnected), .disconnected)
        XCTAssertNil(detector.transition(to: .disconnected))
        XCTAssertEqual(detector.transition(to: .connected("Maison")), .connected("Maison"))
    }

    func testMissingInformationIsIgnored() {
        var detector = WiFiTransitionDetector()
        XCTAssertNil(detector.transition(to: nil))
        _ = detector.transition(to: .connected("Bureau"))
        XCTAssertNil(detector.transition(to: .hidden))
        XCTAssertNil(detector.transition(to: nil))
        XCTAssertNil(detector.transition(to: .connected("Bureau")))
        XCTAssertEqual(detector.transition(to: .connected("Maison")), .connected("Maison"))
    }
}

// MARK: - AutoSwitch de bout en bout (exécuteur simulé)

final class AutoSwitchBehaviorTests: XCTestCase {

    private final class Air: @unchecked Sendable {
        private let lock = NSLock()
        private var interface: NetworkInterface
        init(_ ssid: String?) { interface = Self.wifi(ssid) }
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

    @MainActor
    func testStartupDoesNotApplyAnything() async {
        let bench = Bench(ssid: "Bureau", cooldown: 60, profiles: ["P-Bureau": "Bureau"])
        defer { bench.cleanUp() }
        await bench.join("Bureau")
        XCTAssertEqual(bench.applied, [])
    }

    @MainActor
    func testJoiningANetworkAppliesItsProfile() async {
        let bench = Bench(ssid: "Bureau", cooldown: 60, profiles: ["P-Maison": "Maison"])
        defer { bench.cleanUp() }
        await bench.join("Bureau")
        await bench.join("Maison")
        XCTAssertEqual(bench.applied, ["P-Maison"])
        XCTAssertEqual(bench.history.snapshots.map(\.success), [true])
    }

    @MainActor
    func testDisconnectionProfileIsAppliedOnce() async {
        let bench = Bench(ssid: "Bureau", cooldown: 60, profiles: ["P-Hors ligne": "(disconnected)"])
        defer { bench.cleanUp() }
        await bench.join("Bureau")
        await bench.join(nil)
        await bench.join(nil)
        XCTAssertEqual(bench.applied, ["P-Hors ligne"])
    }

    /// Retour rapide sur un réseau : le profil est appliqué à la fin du délai, pas oublié.
    @MainActor
    func testCooldownPostponesInsteadOfForgetting() async {
        let bench = Bench(ssid: "Autre", cooldown: 1, profiles: ["P-A": "A", "P-B": "B"])
        defer { bench.cleanUp() }
        await bench.join("Autre")
        await bench.join("A")
        await bench.join("B")
        await bench.join("A")
        XCTAssertEqual(bench.applied, ["P-A", "P-B"])
        try? await Task.sleep(for: .milliseconds(1_200))
        XCTAssertEqual(bench.applied, ["P-A", "P-B", "P-A"])
    }

    @MainActor
    func testDisabledServiceDoesNotReplayOldChanges() async {
        let bench = Bench(ssid: "Bureau", cooldown: 60, profiles: ["P-Maison": "Maison"])
        defer { bench.cleanUp() }
        await bench.join("Bureau")
        bench.service.isEnabled = false
        await bench.join("Maison")
        bench.service.isEnabled = true
        await bench.join("Maison")
        XCTAssertEqual(bench.applied, [])
    }

    /// Un changement en attente, remplacé par un plus récent, n'est ni appliqué ni compté comme un échec.
    @MainActor
    func testReplacedSwitchIsNotRecordedAsFailure() async {
        let bench = Bench(ssid: "Autre", cooldown: 60, profiles: ["P-A": "A", "P-B": "B", "P-C": "C"])
        defer { bench.cleanUp() }
        bench.executor.delay = .milliseconds(300)
        await bench.join("Autre")
        await bench.join("A")
        await bench.join("B")
        await bench.join("C")
        try? await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(bench.applied, ["P-A", "P-C"])
        XCTAssertEqual(bench.history.snapshots.map(\.success), [true, true])
    }
}
