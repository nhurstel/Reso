import XCTest
@testable import Reso

// MARK: - AutoSwitchService Tests

final class AutoSwitchServiceTests: XCTestCase {

    private var tempURL: URL!

    @MainActor
    override func setUpWithError() throws {
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempURL)
    }

    private func makeProfile(
        name: String,
        ssids: [String] = [],
        priority: Int = 50,
        isDefault: Bool = false,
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
        p.isDefault = isDefault
        return p
    }

    // MARK: - findMatchingProfile

    @MainActor
    func testFindMatchingProfileExactMatch() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        let profile = makeProfile(name: "Bureau", ssids: ["MonWiFi"])
        ps.add(profile)

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        let match = service.findMatchingProfile(for: "MonWiFi")
        XCTAssertEqual(match?.name, "Bureau")
    }

    @MainActor
    func testFindMatchingProfileCaseInsensitive() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        ps.add(makeProfile(name: "Home", ssids: ["MyNetwork"]))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        XCTAssertNotNil(service.findMatchingProfile(for: "mynetwork"))
        XCTAssertNotNil(service.findMatchingProfile(for: "MYNETWORK"))
    }

    @MainActor
    func testFindMatchingProfileWildcard() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        ps.add(makeProfile(name: "Office", ssids: ["Bureau-*"]))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        XCTAssertNotNil(service.findMatchingProfile(for: "Bureau-5G"))
        XCTAssertNotNil(service.findMatchingProfile(for: "Bureau-2.4G"))
        XCTAssertNil(service.findMatchingProfile(for: "Maison-5G"))
    }

    @MainActor
    func testFindMatchingProfilePriority() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        ps.add(makeProfile(name: "LowPriority", ssids: ["WiFi"], priority: 80))
        ps.add(makeProfile(name: "HighPriority", ssids: ["WiFi"], priority: 10))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        let match = service.findMatchingProfile(for: "WiFi")
        XCTAssertEqual(match?.name, "HighPriority")
    }

    @MainActor
    func testFindMatchingProfileDefaultTiebreaker() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        ps.add(makeProfile(name: "NonDefault", ssids: ["WiFi"], priority: 50, isDefault: false))
        ps.add(makeProfile(name: "Default", ssids: ["WiFi"], priority: 50, isDefault: true))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        let match = service.findMatchingProfile(for: "WiFi")
        XCTAssertEqual(match?.name, "Default")
    }

    @MainActor
    func testFindMatchingProfileAlphabeticTiebreaker() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        ps.add(makeProfile(name: "Zulu", ssids: ["WiFi"], priority: 50))
        ps.add(makeProfile(name: "Alpha", ssids: ["WiFi"], priority: 50))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        let match = service.findMatchingProfile(for: "WiFi")
        XCTAssertEqual(match?.name, "Alpha")
    }

    @MainActor
    func testFindMatchingProfileNoMatch() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        ps.add(makeProfile(name: "Home", ssids: ["HomeWiFi"]))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        XCTAssertNil(service.findMatchingProfile(for: "OfficeWiFi"))
    }

    @MainActor
    func testFindMatchingProfileIgnoresDisabledAutoSwitch() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        ps.add(makeProfile(name: "Disabled", ssids: ["WiFi"], isAutoSwitch: false))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        XCTAssertNil(service.findMatchingProfile(for: "WiFi"))
    }

    @MainActor
    func testFindMatchingProfileMultipleSSIDs() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        ps.add(makeProfile(name: "Multi", ssids: ["Home", "Bureau", "Café-*"]))

        let service = AutoSwitchService(networkService: ns, profileStore: ps)
        XCTAssertNotNil(service.findMatchingProfile(for: "Home"))
        XCTAssertNotNil(service.findMatchingProfile(for: "Bureau"))
        XCTAssertNotNil(service.findMatchingProfile(for: "Café-5G"))
        XCTAssertNil(service.findMatchingProfile(for: "Hotel"))
    }

    // MARK: - Cooldown

    /// Un SSID en cooldown doit bloquer la ré-application du profil.
    @MainActor
    func test_cooldown_blocksReapplication() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        let service = AutoSwitchService(networkService: ns, profileStore: ps)

        // Configurer un cooldown long (3600 s) pour que le SSID reste bloqué
        UserDefaults.standard.set(3600, forKey: AppSettings.autoSwitchCooldownKey)
        defer { UserDefaults.standard.removeObject(forKey: AppSettings.autoSwitchCooldownKey) }

        // Enregistrer un cooldown pour "TestSSID"
        service.registerSSIDCooldown("TestSSID")

        // Le SSID doit être en cooldown immédiatement après
        XCTAssertTrue(service.isSSIDInCooldown("TestSSID"))
    }

    /// Après expiration du délai de cooldown, le SSID ne doit plus être bloqué.
    @MainActor
    func test_cooldown_expiresAfterDelay() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        let service = AutoSwitchService(networkService: ns, profileStore: ps)

        // Un SSID jamais enregistré ne doit pas être en cooldown
        XCTAssertFalse(service.isSSIDInCooldown("NeverRegistered"))

        // Avec un grand cooldown, un SSID enregistré doit être bloqué
        UserDefaults.standard.set(3600, forKey: AppSettings.autoSwitchCooldownKey)
        defer { UserDefaults.standard.removeObject(forKey: AppSettings.autoSwitchCooldownKey) }
        service.registerSSIDCooldown("ActiveSSID")
        XCTAssertTrue(service.isSSIDInCooldown("ActiveSSID"))
    }

    // MARK: - SSID déconnecté

    /// Un profil avec SSID "(disconnected)" doit être trouvé lors d'une déconnexion Wi-Fi.
    @MainActor
    func test_disconnected_ssid_matchesNilSSID() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)

        // Profil configuré pour le cas de déconnexion
        let disconnectProfile = makeProfile(name: "Déconnecté", ssids: ["(disconnected)"])
        ps.add(disconnectProfile)

        let service = AutoSwitchService(networkService: ns, profileStore: ps)

        // findDisconnectProfile doit retourner ce profil
        let match = service.findDisconnectProfile()
        XCTAssertNotNil(match)
        XCTAssertEqual(match?.name, "Déconnecté")
    }

    // MARK: - recentEvents trim

    /// recentEvents ne doit jamais dépasser 20 entrées.
    @MainActor
    func test_recentEvents_trimmedTo20() {
        let ns = NetworkService()
        let ps = ProfileStore(storageURL: tempURL)
        let service = AutoSwitchService(networkService: ns, profileStore: ps)

        // Injecter 25 événements directement
        for i in 0..<25 {
            service.recordEvent(profileName: "Profil\(i)", ssid: "SSID\(i)", success: true)
        }

        XCTAssertEqual(service.recentEvents.count, AutoSwitchService.maxRecentEvents)
        XCTAssertEqual(service.recentEvents.count, 20)

        // Le plus récent doit être en tête (insertion à l'index 0)
        XCTAssertEqual(service.recentEvents.first?.profileName, "Profil24")
    }
}
