import XCTest
@testable import Reso

// MARK: - Saved settings of an interface ↔ profile

final class SavedSettingsTests: XCTestCase {

    /// Every kind of setting Reso can apply.
    private let complete = ServiceConfiguration(
        ipv4: .manual(address: "10.0.0.5", mask: "255.255.0.0", router: "10.0.0.1"),
        ipv6: .manual(address: "2001:db8::5", prefix: 56, router: "2001:db8::1"),
        dnsServers: ["10.0.0.2", "2001:db8::2"],
        searchDomains: ["corp.example", "example.com"],
        webProxy: .init(host: "web.example.com", port: 3128),
        secureWebProxy: .init(host: "secure.example.com", port: 3129),
        socksProxy: .init(host: "socks.example.com", port: 1080),
        pacURL: "http://example.com/proxy.pac",
        bypassDomains: ["*.local", "169.254/16", "192.168.*"])

    private func interface(_ configuration: ServiceConfiguration?) -> NetworkInterface {
        var interface = NetworkInterface.mockWifi
        interface.configuration = configuration
        switch configuration?.ipv4 {
        case .dhcp:   interface.ipv4Method = .dhcp
        case .manual: interface.ipv4Method = .manual
        default:      interface.ipv4Method = nil
        }
        return interface
    }

    private func saved(_ configuration: ServiceConfiguration) -> NetworkProfile {
        .snapshot(from: interface(configuration), named: "Saved")
    }

    // MARK: - Save as Profile

    /// Saving then applying used to turn proxies off, clear the search domains and reset IPv6.
    func testSavedProfileKeepsEverySetting() {
        XCTAssertEqual(saved(complete).configuration, complete)
        XCTAssertEqual(ProfileValidator.problems(in: saved(complete)), [])
    }

    func testSavedDHCPInterfaceKeepsItsOtherSettings() {
        let configuration = ServiceConfiguration(
            ipv4: .dhcp, ipv6: .off, dnsServers: ["9.9.9.9"], searchDomains: ["example.com"])
        XCTAssertEqual(saved(configuration).configuration, configuration)
    }

    /// "Same proxy for HTTPS" is on by default: it would turn on a proxy that was off.
    func testSavedWebProxyDoesNotTurnOnTheSecureOne() {
        let web = ServiceConfiguration(webProxy: .init(host: "web.example.com", port: 3128))
        XCTAssertEqual(saved(web).configuration, web)
        let secure = ServiceConfiguration(secureWebProxy: .init(host: "web.example.com", port: 3128))
        XCTAssertEqual(saved(secure).configuration, secure)
    }

    /// The same commands rebuild the same settings.
    func testAppliedCommandsCarryTheSavedSettings() throws {
        let commands = try NetworkCommandPlanner.commands(for: saved(complete), service: "Wi-Fi").map(\.arguments)
        for expected in [
            ["-setmanual", "Wi-Fi", "10.0.0.5", "255.255.0.0", "10.0.0.1"],
            ["-setsearchdomains", "Wi-Fi", "corp.example", "example.com"],
            ["-setv6manual", "Wi-Fi", "2001:db8::5", "56", "2001:db8::1"],
            ["-setsecurewebproxy", "Wi-Fi", "secure.example.com", "3129", "off"],
            ["-setautoproxyurl", "Wi-Fi", "http://example.com/proxy.pac"],
            ["-setproxybypassdomains", "Wi-Fi", "*.local", "169.254/16", "192.168.*"],
        ] { XCTAssertTrue(commands.contains(expected), "\(expected)") }
    }

    /// A VPN has no network service: what is displayed is all there is.
    func testInterfaceWithoutServiceKeepsWhatIsDisplayed() {
        let profile = NetworkProfile.snapshot(from: interface(nil), named: "Saved")
        XCTAssertEqual(profile.ipAddress, "192.168.1.42")
        XCTAssertEqual(profile.dnsServers, ["1.1.1.1", "8.8.8.8"])
    }

    @MainActor
    func testCopyToProfileFillsTheWholeForm() {
        let form = ProfileFormViewModel()
        form.populate(from: interface(complete))
        XCTAssertEqual(form.buildProfile().configuration, complete)
    }

    /// The button copies the network settings: the rest of the profile belongs to the user.
    @MainActor
    func testCopyToProfileKeepsTheOtherFields() {
        var profile = NetworkProfile(name: "Office", interfaceName: "en5", interfaceDisplayName: "Ethernet")
        profile.notes = "Second floor"
        profile.autoSwitchSSIDs = ["Office"]
        let form = ProfileFormViewModel(editing: profile)
        form.populate(from: interface(complete))
        let result = form.buildProfile()
        XCTAssertEqual(result.id, profile.id)
        XCTAssertEqual(result.name, "Office")
        XCTAssertEqual(result.notes, "Second floor")
        XCTAssertEqual(result.autoSwitchSSIDs, ["Office"])
        XCTAssertEqual(result.interfaceName, "en0")
    }

    // MARK: - IPv6 gateway

    func testInvalidIPv6GatewayIsRefused() {
        var profile = saved(complete)
        profile.ipv6Gateway = "10.0.0.1"
        XCTAssertEqual(ProfileValidator.problems(in: profile).count, 1)
        profile.ipv6Gateway = ""
        XCTAssertEqual(ProfileValidator.problems(in: profile), [])
    }

    /// Profiles saved by earlier versions have no IPv6 gateway.
    func testOldProfilesAreStillRead() throws {
        let json = #"{"name":"Old","interfaceName":"en0","interfaceDisplayName":"Wi-Fi","ipv6Mode":"Manuel","ipv6Address":"2001:db8::5"}"#
        let profile = try JSONDecoder().decode(NetworkProfile.self, from: Data(json.utf8))
        XCTAssertEqual(profile.ipv6Gateway, "")
        XCTAssertEqual(profile.ipv6Address, "2001:db8::5")
    }

    // MARK: - Active profile

    private func isActive(_ profile: NetworkProfile, on configuration: ServiceConfiguration?) -> Bool {
        ActiveProfiles.ids(profiles: [profile], interfaces: [interface(configuration)], history: []) == [profile.id]
    }

    func testProfileIsActiveWhenEverySettingMatches() {
        XCTAssertTrue(isActive(saved(complete), on: complete))
    }

    /// "Active" used to compare the address only.
    func testAnyOtherSettingMakesTheProfileInactive() {
        let changes: [(String, (inout ServiceConfiguration) -> Void)] = [
            ("mask", { $0.ipv4 = .manual(address: "10.0.0.5", mask: "255.255.255.0", router: "10.0.0.1") }),
            ("gateway", { $0.ipv4 = .manual(address: "10.0.0.5", mask: "255.255.0.0", router: nil) }),
            ("DNS", { $0.dnsServers = ["10.0.0.2"] }),
            ("DNS order", { $0.dnsServers.reverse() }),
            ("search domains", { $0.searchDomains = [] }),
            ("IPv6", { $0.ipv6 = .automatic }),
            ("web proxy", { $0.webProxy = nil }),
            ("secure web proxy", { $0.secureWebProxy = .init(host: "secure.example.com", port: 1) }),
            ("SOCKS proxy", { $0.socksProxy = nil }),
            ("PAC", { $0.pacURL = nil }),
            ("bypass", { $0.bypassDomains = [] }),
        ]
        for (name, change) in changes {
            var current = complete
            change(&current)
            XCTAssertFalse(isActive(saved(complete), on: current), name)
        }
    }

    /// Without a proxy, Reso leaves the bypass list of macOS alone.
    func testBypassListWithoutProxyIsIgnored() {
        let fixed = ServiceConfiguration.IPv4.manual(address: "10.0.0.5", mask: "255.255.255.0", router: nil)
        var current = ServiceConfiguration(ipv4: fixed)
        let profile = saved(current)
        current.bypassDomains = ["*.local", "169.254/16"]
        XCTAssertTrue(isActive(profile, on: current))
    }

    func testIPv6SpellingDoesNotMatter() {
        var profile = saved(complete)
        profile.ipv6Address = "2001:0DB8:0:0::5"
        profile.dnsServers = ["10.0.0.2", "2001:DB8::2"]
        XCTAssertTrue(isActive(profile, on: complete))
    }

    /// Nothing to compare with: better no state than a wrong one.
    func testProfileIsNotActiveWhenTheSettingsAreUnknown() {
        XCTAssertFalse(isActive(saved(complete), on: nil))
    }

    // MARK: - IPv6 address shown

    /// `fe80::` only works on the local link: it used to hide the address used on the Internet.
    func testGlobalIPv6AddressIsPreferred() {
        XCTAssertEqual(NetworkService.preferredIPv6(["fe80::1", "2001:db8::5", "2001:db8::6"]), "2001:db8::5")
        XCTAssertEqual(NetworkService.preferredIPv6(["fe80::1", "fd00::5"]), "fd00::5")
        XCTAssertEqual(NetworkService.preferredIPv6(["fd00::5", "2001:db8::5"]), "2001:db8::5")
        XCTAssertEqual(NetworkService.preferredIPv6(["fe80::1"]), "fe80::1")
        XCTAssertEqual(NetworkService.preferredIPv6(["feb0::1", "2001:db8::5"]), "2001:db8::5")
        XCTAssertNil(NetworkService.preferredIPv6([]))
    }
}
