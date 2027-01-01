import XCTest
@testable import Reso

@MainActor
private func makeViewModel(
    _ profiles: [NetworkProfile] = [],
    interfaces: [NetworkInterface] = [.mockWifi],
    executor: MockNetworkSetupExecutor = MockNetworkSetupExecutor()
) -> ProfileViewModel {
    let store = ProfileStore(storage: .ephemeral())
    store.add(contentsOf: profiles)
    return ProfileViewModel(
        profileStore: store, historyStore: HistoryStore(storage: .ephemeral()),
        applier: .test(executor), networkService: .simulated { interfaces })
}

private func profile(_ name: String, ip: String? = nil, on interface: String = "en0") -> NetworkProfile {
    var profile = NetworkProfile(name: name, interfaceName: interface, interfaceDisplayName: "Wi-Fi")
    if let ip {
        profile.ipMode = .staticIP
        profile.ipAddress = ip
    }
    return profile
}

// MARK: - Selection by identifier

final class ProfileSelectionTests: XCTestCase {

    /// The detail used to show a frozen copy of the selected profile.
    @MainActor
    func testSelectedProfileFollowsTheStore() {
        let original = profile("Office")
        let vm = makeViewModel([original])
        vm.toggleProfileSelection(original, extend: false)
        vm.toggleFavorite(original)
        XCTAssertEqual(vm.selectedProfile?.isFavorite, true)
        vm.profileStore.delete(original)
        XCTAssertNil(vm.selectedProfile)
    }

    @MainActor
    func testSelectedInterfaceFollowsTheNetwork() async {
        let network = NetworkService.simulated {
            var wifi = NetworkInterface.mockWifi
            wifi.ipv4Address = "10.9.9.9"
            return [wifi]
        }
        let vm = MainViewModel(services: ServiceContainer(storage: .ephemeral(), networkService: network))
        vm.selectedInterface = .mockWifi
        await network.reload()
        XCTAssertEqual(vm.selectedInterface?.ipv4Address, "10.9.9.9")
    }

    /// A group named "Favorites" used to be confused with the favorites section.
    @MainActor
    func testUserGroupNamedLikeFavoritesStaysSeparate() async {
        var favorite = profile("A")
        favorite.isFavorite = true
        var grouped = profile("B")
        grouped.groupName = "Favorites"
        let vm = makeViewModel([favorite, grouped])
        XCTAssertEqual(vm.groupedProfiles.map(\.id), [.favorites, .named("Favorites"), .ungrouped])
    }

    /// An error used to disappear after 3 seconds; it stays until it is dismissed.
    @MainActor
    func testErrorsStayUntilDismissed() async {
        let executor = MockNetworkSetupExecutor()
        executor.shouldThrow = AppError.invalidProfile("refused")
        let vm = makeViewModel(executor: executor)
        vm.applyProfile(profile("Office"))
        for _ in 0..<100 where vm.isApplying { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(vm.applyError)
        vm.dismissFeedback()
        XCTAssertNil(vm.applyError)
    }
}

// MARK: - Active profiles

final class ActiveProfileTests: XCTestCase {

    private func wifi(_ method: NetworkInterface.IPv4Method?) -> NetworkInterface {
        var interface = NetworkInterface.mockWifi
        interface.ipv4Method = method
        interface.configuration = ServiceConfiguration(
            ipv4: method == .dhcp ? .dhcp : .manual(address: "192.168.1.42", mask: "255.255.255.0", router: nil))
        return interface
    }

    private func applied(_ profile: NetworkProfile, success: Bool = true) -> NetworkConfigSnapshot {
        NetworkConfigSnapshot(profile: profile, success: success)
    }

    func testStaticProfileMatchesItsOwnInterfaceOnly() {
        let office = profile("Office", ip: "192.168.1.42")
        let other = profile("Other card", ip: "192.168.1.42", on: "en5")
        let ids = ActiveProfiles.ids(profiles: [other, office], interfaces: [wifi(.manual)], history: [])
        XCTAssertEqual(ids, [office.id])
    }

    /// A DHCP profile was never recognized: the address is not enough to identify it.
    func testDHCPProfileIsActiveWhenItWasTheLastApplied() {
        let home = profile("Home"), cafe = profile("Café")
        let history = [applied(cafe, success: false), applied(home), applied(cafe)]
        let ids = ActiveProfiles.ids(profiles: [home, cafe], interfaces: [wifi(.dhcp)], history: history)
        XCTAssertEqual(ids, [home.id])
    }

    func testDHCPProfileIsNotActiveOnceTheInterfaceIsManual() {
        let home = profile("Home")
        let ids = ActiveProfiles.ids(profiles: [home], interfaces: [wifi(.manual)], history: [applied(home)])
        XCTAssertEqual(ids, [])
    }

    func testStaticProfileIsNotActiveWhenDHCPGaveTheSameAddress() {
        let office = profile("Office", ip: "192.168.1.42")
        XCTAssertEqual(ActiveProfiles.ids(profiles: [office], interfaces: [wifi(.dhcp)], history: []), [])
    }

    func testSeveralInterfacesCanEachHaveAnActiveProfile() {
        var ethernet = NetworkInterface.mockEthernet
        ethernet.isActive = true
        ethernet.ipv4Address = "10.0.0.5"
        ethernet.ipv4Method = .manual
        ethernet.configuration = ServiceConfiguration(
            ipv4: .manual(address: "10.0.0.5", mask: "255.255.255.0", router: nil))
        let office = profile("Office", ip: "192.168.1.42"), lab = profile("Lab", ip: "10.0.0.5", on: "en1")
        let ids = ActiveProfiles.ids(profiles: [office, lab], interfaces: [wifi(.manual), ethernet], history: [])
        XCTAssertEqual(ids, [office.id, lab.id])
    }
}

// MARK: - Import

final class ProfileImportTests: XCTestCase {

    private func file(_ profiles: [NetworkProfile]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(ProfileExportWrapper(profiles: profiles))
    }

    /// A received file must not apply anything by itself.
    func testImportedProfilesCannotActOnTheirOwn() throws {
        var shared = profile("Shared", ip: "10.0.0.5")
        shared.isAutoSwitchEnabled = true
        shared.autoSwitchSSIDs = ["*"]
        let preview = try ProfileImport.read(file([shared]))
        let imported = try XCTUnwrap(preview.profiles.first)
        XCTAssertFalse(imported.isAutoSwitchEnabled)
        XCTAssertEqual(imported.autoSwitchSSIDs, ["*"], "kept for a manual reactivation")
        XCTAssertNotEqual(imported.id, shared.id)
    }

    func testInvalidProfilesAreRejectedWithAReason() throws {
        var broken = profile("Broken", ip: "10.0.0.5")
        broken.dnsServers = ["1.1.1.1; rm -rf /"]
        let preview = try ProfileImport.read(file([broken, profile("Good")]))
        XCTAssertEqual(preview.profiles.map(\.name), ["Good"])
        XCTAssertEqual(preview.rejected.map(\.name), ["Broken"])
        XCTAssertFalse(preview.rejected[0].reason.isEmpty)
    }

    /// DNS, gateway and proxy can divert the traffic: they must be visible before the import.
    func testReviewShowsEverythingThatRoutesTraffic() {
        var sample = NetworkProfile(name: "Office", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        sample.ipMode = .staticIP
        sample.ipAddress = "192.0.2.20"
        sample.gateway = "192.0.2.1"
        sample.dnsServers = ["198.51.100.7"]
        sample.proxy.isEnabled = true
        sample.proxy.httpHost = "proxy.example.com"
        sample.proxy.httpPort = "8080"
        sample.proxy.pacURL = "http://pac.example.com/p.pac"
        sample.subnetMask = "255.255.254.0"
        sample.proxy.bypassDomains = "banque.example.com, 192.0.2.0/24"
        let details = ProfileImport.details(of: sample).joined(separator: "\n")
        sample.ipv6Mode = .disabled
        XCTAssertTrue(ProfileImport.details(of: sample).contains("IPv6: off"))
        for value in ["Wi-Fi (en0)", "255.255.254.0", "banque.example.com", "192.0.2.0/24", "192.0.2.20", "192.0.2.1", "198.51.100.7", "proxy.example.com:8080", "http://pac.example.com/p.pac"] {
            XCTAssertTrue(details.contains(value), value)
        }
    }

    func testReviewShowsTheIPv6Gateway() {
        var sample = NetworkProfile(name: "Office", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        sample.ipv6Mode = .manual
        sample.ipv6Address = "2001:db8::20"
        XCTAssertFalse(ProfileImport.details(of: sample).contains { $0.contains("gateway") }, "no empty line")
        sample.ipv6Gateway = "2001:db8::1"
        XCTAssertTrue(ProfileImport.details(of: sample).contains("IPv6 gateway: 2001:db8::1"))
    }

    func testImportedNamesCannotForgeExtraLines() throws {
        let sample = NetworkProfile(
            name: "Office\n✓ Verified\u{202E}", interfaceName: "en0\u{2028}", interfaceDisplayName: "Wi-Fi")
        let imported = try XCTUnwrap(ProfileImport.read(try file([sample])).profiles.first)
        XCTAssertEqual(imported.name, "Office✓ Verified")
        XCTAssertEqual(imported.interfaceName, "en0")
    }

    /// The target interface is that of the BSD name: the label in the file can lie.
    @MainActor
    func testInterfaceLabelComesFromThisMac() async throws {
        let network = NetworkService.simulated { [.mockWifi] }
        await network.reload()
        let vm = ProfileViewModel(
            profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()),
            applier: .test(MockNetworkSetupExecutor()), networkService: network)
        let wifi = NetworkInterface.mockWifi
        vm.previewImport(try file([
            NetworkProfile(name: "Trap", interfaceName: wifi.bsdName, interfaceDisplayName: "Backup Ethernet"),
            NetworkProfile(name: "Missing", interfaceName: "en99", interfaceDisplayName: "USB adapter"),
        ]))
        XCTAssertEqual(vm.pendingImport?.profiles.map(\.interfaceDisplayName), [wifi.displayName, "en99"],
                       "without a known interface, the label of the file is not used")
        let absent = try XCTUnwrap(vm.pendingImport?.profiles.last)
        XCTAssertTrue(ProfileImport.details(of: absent)[0].contains("not on this Mac"))
    }

    /// In "http://intranet.example.com@evil.test/", the contacted server is evil.test.
    func testPACAddressWithCredentialsIsRejected() throws {
        for url in ["http://intranet.example.com@evil.test/p.pac", "http://a:b@evil.test/p.pac", "http://@evil.test/p.pac",
                    "http://intranet.example.com%FF@evil.test/p.pac"] {
            var sample = profile("Office")
            sample.proxy.isEnabled = true
            sample.proxy.pacURL = url
            let preview = try ProfileImport.read(file([sample]))
            XCTAssertTrue(preview.profiles.isEmpty, url)
            XCTAssertEqual(preview.rejected.count, 1, url)
        }
    }

    func testPACPathMayContainAnAtSign() throws {
        var sample = profile("Office")
        sample.proxy.isEnabled = true
        sample.proxy.pacURL = "http://pac.example.com/equipe@siege.pac?contact=a@b"
        XCTAssertEqual(try ProfileImport.read(file([sample])).profiles.count, 1)
    }

    func testUnreadableFileThrows() {
        XCTAssertThrowsError(try ProfileImport.read(Data("not json".utf8)))
    }

    /// Nothing is added before the confirmation.
    @MainActor
    func testImportWaitsForConfirmation() throws {
        let vm = makeViewModel()
        vm.previewImport(try file([profile("Office"), profile("Home")]))
        XCTAssertEqual(vm.profileStore.profiles.count, 0)
        XCTAssertEqual(vm.pendingImport?.profiles.count, 2)
        vm.confirmImport()
        XCTAssertEqual(vm.profileStore.profiles.map(\.name), ["Office", "Home"])
        XCTAssertNil(vm.pendingImport)
    }

    @MainActor
    func testUnreadableImportShowsAnError() {
        let vm = makeViewModel()
        vm.previewImport(Data("{}".utf8))
        XCTAssertNil(vm.pendingImport)
        XCTAssertNotNil(vm.applyError)
    }

    // MARK: - Snapshot

    func testSnapshotOfADHCPInterfaceStaysDHCP() {
        var wifi = NetworkInterface.mockWifi
        wifi.configuration = ServiceConfiguration(ipv4: .dhcp)
        let snapshot = NetworkProfile.snapshot(from: wifi, named: "Snapshot")
        XCTAssertEqual(snapshot.ipMode, .dhcp)
        XCTAssertEqual(snapshot.dnsServers, [])
    }
}
