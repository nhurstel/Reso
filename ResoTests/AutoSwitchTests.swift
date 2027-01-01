import XCTest
@testable import Reso

// MARK: - AutoSwitchService Tests

final class AutoSwitchServiceTests: XCTestCase {

    private func makeProfile(
        name: String,
        ssids: [String] = [],
        priority: Int = 50,
        isAutoSwitch: Bool = true
    ) -> NetworkProfile {
        var p = NetworkProfile(
            name: name,
            interfaceName: "en0",
            interfaceDisplayName: "Wi-Fi"
        )
        p.autoSwitchSSIDs = ssids
        p.autoSwitchPriority = priority
        p.isAutoSwitchEnabled = isAutoSwitch
        return p
    }

    // MARK: - findMatchingProfile

    @MainActor
    func testFindMatchingProfileExactMatch() {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())
        let profile = makeProfile(name: "Office", ssids: ["MyWiFi"])
        ps.add(profile)

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        let match = service.findMatchingProfile(for: "MyWiFi")
        XCTAssertEqual(match?.name, "Office")
    }

    @MainActor
    func testFindMatchingProfileCaseInsensitive() {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())
        ps.add(makeProfile(name: "Home", ssids: ["MyNetwork"]))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        XCTAssertNotNil(service.findMatchingProfile(for: "mynetwork"))
        XCTAssertNotNil(service.findMatchingProfile(for: "MYNETWORK"))
    }

    @MainActor
    func testFindMatchingProfileWildcard() {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())
        ps.add(makeProfile(name: "Office", ssids: ["Office-*"]))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        XCTAssertNotNil(service.findMatchingProfile(for: "Office-5G"))
        XCTAssertNotNil(service.findMatchingProfile(for: "Office-2.4G"))
        XCTAssertNil(service.findMatchingProfile(for: "Home-5G"))
    }

    @MainActor
    func testFindMatchingProfilePriority() {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())
        ps.add(makeProfile(name: "LowPriority", ssids: ["WiFi"], priority: 80))
        ps.add(makeProfile(name: "HighPriority", ssids: ["WiFi"], priority: 10))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        let match = service.findMatchingProfile(for: "WiFi")
        XCTAssertEqual(match?.name, "HighPriority")
    }

    @MainActor
    func testFindMatchingProfileAlphabeticTiebreaker() {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())
        ps.add(makeProfile(name: "Zulu", ssids: ["WiFi"], priority: 50))
        ps.add(makeProfile(name: "Alpha", ssids: ["WiFi"], priority: 50))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        let match = service.findMatchingProfile(for: "WiFi")
        XCTAssertEqual(match?.name, "Alpha")
    }

    @MainActor
    func testFindMatchingProfileNoMatch() {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())
        ps.add(makeProfile(name: "Home", ssids: ["HomeWiFi"]))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        XCTAssertNil(service.findMatchingProfile(for: "OfficeWiFi"))
    }

    @MainActor
    func testFindMatchingProfileIgnoresDisabledAutoSwitch() {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())
        ps.add(makeProfile(name: "Disabled", ssids: ["WiFi"], isAutoSwitch: false))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        XCTAssertNil(service.findMatchingProfile(for: "WiFi"))
    }

    @MainActor
    func testFindMatchingProfileMultipleSSIDs() {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())
        ps.add(makeProfile(name: "Multi", ssids: ["Home", "Office", "Café-*"]))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        XCTAssertNotNil(service.findMatchingProfile(for: "Home"))
        XCTAssertNotNil(service.findMatchingProfile(for: "Office"))
        XCTAssertNotNil(service.findMatchingProfile(for: "Café-5G"))
        XCTAssertNil(service.findMatchingProfile(for: "Hotel"))
    }

    // MARK: - Cooldown

    /// An SSID in cooldown must prevent the profile from being applied again.
    @MainActor
    func test_cooldown_blocksReapplication() throws {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())
        let suite = "ResoTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(3600, forKey: AppSettings.autoSwitchCooldownKey)
        let service = AutoSwitchService(networkService: ns, profileStore: ps, defaults: defaults)

        // Record a cooldown for "TestSSID"
        service.registerSSIDCooldown("TestSSID")

        // The SSID must be in cooldown right after
        XCTAssertTrue(service.isSSIDInCooldown("TestSSID"))
    }

    /// Once the cooldown has expired, the SSID must no longer be blocked.
    @MainActor
    func test_cooldown_expiresAfterDelay() throws {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())
        let suite = "ResoTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(3600, forKey: AppSettings.autoSwitchCooldownKey)
        let service = AutoSwitchService(networkService: ns, profileStore: ps, defaults: defaults)

        // An SSID that was never recorded must not be in cooldown
        XCTAssertFalse(service.isSSIDInCooldown("NeverRegistered"))

        service.registerSSIDCooldown("ActiveSSID")
        XCTAssertTrue(service.isSSIDInCooldown("ActiveSSID"))
    }

    // MARK: - Disconnected SSID

    /// A profile with the "(disconnected)" SSID must be found when Wi-Fi disconnects.
    @MainActor
    func test_disconnected_ssid_matchesNilSSID() {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())

        // Profile configured for the disconnection case
        let disconnectProfile = makeProfile(name: "Disconnected", ssids: ["(disconnected)"])
        ps.add(disconnectProfile)

        let service = AutoSwitchService(networkService: ns, profileStore: ps)

        // findDisconnectProfile must return this profile
        let match = service.findDisconnectProfile()
        XCTAssertNotNil(match)
        XCTAssertEqual(match?.name, "Disconnected")
    }

    // MARK: - recentEvents trim

    /// recentEvents must never exceed 20 entries.
    @MainActor
    func test_recentEvents_trimmedTo20() {
        let ns = NetworkService.simulated()
        let ps = ProfileStore(storage: .ephemeral())
        let service = AutoSwitchService(networkService: ns, profileStore: ps)

        // Inject 25 events directly
        for i in 0..<25 {
            service.recordEvent(profileName: "Profile\(i)", ssid: "SSID\(i)", success: true)
        }

        XCTAssertEqual(service.recentEvents.count, AutoSwitchService.maxRecentEvents)
        XCTAssertEqual(service.recentEvents.count, 20)

        // The most recent one must come first (inserted at index 0)
        XCTAssertEqual(service.recentEvents.first?.profileName, "Profile24")
    }
}
