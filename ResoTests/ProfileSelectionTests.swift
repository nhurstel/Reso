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

// MARK: - Sélection par identifiant

final class ProfileSelectionTests: XCTestCase {

    /// Le détail affichait une copie figée du profil sélectionné.
    @MainActor
    func testSelectedProfileFollowsTheStore() {
        let original = profile("Bureau")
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

    /// Un groupe nommé « Favoris » se confondait avec la section des favoris.
    @MainActor
    func testUserGroupNamedLikeFavoritesStaysSeparate() async {
        var favorite = profile("A")
        favorite.isFavorite = true
        var grouped = profile("B")
        grouped.groupName = "Favoris"
        let vm = makeViewModel([favorite, grouped])
        XCTAssertEqual(vm.groupedProfiles.count, 2)
        XCTAssertEqual(Set(vm.groupedProfiles.map(\.id)).count, 2)
    }

    /// Une erreur disparaissait après 3 secondes ; elle reste jusqu'à ce qu'on la ferme.
    @MainActor
    func testErrorsStayUntilDismissed() async {
        let executor = MockNetworkSetupExecutor()
        executor.shouldThrow = AppError.invalidProfile("refusé")
        let vm = makeViewModel(executor: executor)
        vm.applyProfile(profile("Bureau"))
        for _ in 0..<100 where vm.isApplying { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(vm.applyError)
        vm.dismissFeedback()
        XCTAssertNil(vm.applyError)
    }
}

// MARK: - Profils actifs

final class ActiveProfileTests: XCTestCase {

    private func wifi(_ method: NetworkInterface.IPv4Method?) -> NetworkInterface {
        var interface = NetworkInterface.mockWifi
        interface.ipv4Method = method
        return interface
    }

    private func applied(_ profile: NetworkProfile, success: Bool = true) -> NetworkConfigSnapshot {
        NetworkConfigSnapshot(profile: profile, success: success)
    }

    func testStaticProfileMatchesItsOwnInterfaceOnly() {
        let bureau = profile("Bureau", ip: "192.168.1.42")
        let other = profile("Autre carte", ip: "192.168.1.42", on: "en5")
        let ids = ActiveProfiles.ids(profiles: [other, bureau], interfaces: [wifi(.manual)], history: [])
        XCTAssertEqual(ids, [bureau.id])
    }

    /// Un profil DHCP n'était jamais reconnu : l'adresse ne permet pas de l'identifier.
    func testDHCPProfileIsActiveWhenItWasTheLastApplied() {
        let home = profile("Maison"), cafe = profile("Café")
        let history = [applied(cafe, success: false), applied(home), applied(cafe)]
        let ids = ActiveProfiles.ids(profiles: [home, cafe], interfaces: [wifi(.dhcp)], history: history)
        XCTAssertEqual(ids, [home.id])
    }

    func testDHCPProfileIsNotActiveOnceTheInterfaceIsManual() {
        let home = profile("Maison")
        let ids = ActiveProfiles.ids(profiles: [home], interfaces: [wifi(.manual)], history: [applied(home)])
        XCTAssertEqual(ids, [])
    }

    func testStaticProfileIsNotActiveWhenDHCPGaveTheSameAddress() {
        let bureau = profile("Bureau", ip: "192.168.1.42")
        XCTAssertEqual(ActiveProfiles.ids(profiles: [bureau], interfaces: [wifi(.dhcp)], history: []), [])
    }

    func testSeveralInterfacesCanEachHaveAnActiveProfile() {
        var ethernet = NetworkInterface.mockEthernet
        ethernet.isActive = true
        ethernet.ipv4Address = "10.0.0.5"
        ethernet.ipv4Method = .manual
        let bureau = profile("Bureau", ip: "192.168.1.42"), lab = profile("Labo", ip: "10.0.0.5", on: "en1")
        let ids = ActiveProfiles.ids(profiles: [bureau, lab], interfaces: [wifi(.manual), ethernet], history: [])
        XCTAssertEqual(ids, [bureau.id, lab.id])
    }
}

// MARK: - Import

final class ProfileImportTests: XCTestCase {

    private func file(_ profiles: [NetworkProfile]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(ProfileExportWrapper(profiles: profiles))
    }

    /// Un fichier reçu ne doit rien appliquer tout seul ni prendre la place du profil par défaut.
    func testImportedProfilesCannotActOnTheirOwn() throws {
        var shared = profile("Partagé", ip: "10.0.0.5")
        shared.isDefault = true
        shared.isAutoSwitchEnabled = true
        shared.autoSwitchSSIDs = ["*"]
        let preview = try ProfileImport.read(file([shared]))
        let imported = try XCTUnwrap(preview.profiles.first)
        XCTAssertFalse(imported.isDefault)
        XCTAssertFalse(imported.isAutoSwitchEnabled)
        XCTAssertEqual(imported.autoSwitchSSIDs, ["*"], "conservés pour une réactivation manuelle")
        XCTAssertNotEqual(imported.id, shared.id)
    }

    func testInvalidProfilesAreRejectedWithAReason() throws {
        var broken = profile("Cassé", ip: "10.0.0.5")
        broken.dnsServers = ["1.1.1.1; rm -rf /"]
        let preview = try ProfileImport.read(file([broken, profile("Bon")]))
        XCTAssertEqual(preview.profiles.map(\.name), ["Bon"])
        XCTAssertEqual(preview.rejected.map(\.name), ["Cassé"])
        XCTAssertFalse(preview.rejected[0].reason.isEmpty)
    }

    /// DNS, passerelle et proxy peuvent détourner le trafic : ils doivent être visibles avant l'import.
    func testReviewShowsEverythingThatRoutesTraffic() {
        var sample = NetworkProfile(name: "Bureau", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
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
        XCTAssertTrue(ProfileImport.details(of: sample).contains("IPv6\u{a0}: désactivé"))
        for value in ["Wi-Fi (en0)", "255.255.254.0", "banque.example.com", "192.0.2.0/24", "192.0.2.20", "192.0.2.1", "198.51.100.7", "proxy.example.com:8080", "http://pac.example.com/p.pac"] {
            XCTAssertTrue(details.contains(value), value)
        }
    }

    func testImportedNamesCannotForgeExtraLines() throws {
        let sample = NetworkProfile(
            name: "Bureau\n✓ Vérifié\u{202E}", interfaceName: "en0\u{2028}", interfaceDisplayName: "Wi-Fi")
        let imported = try XCTUnwrap(ProfileImport.read(try file([sample])).profiles.first)
        XCTAssertEqual(imported.name, "Bureau✓ Vérifié")
        XCTAssertEqual(imported.interfaceName, "en0")
    }

    /// L'interface visée est celle du nom technique : l'étiquette du fichier peut mentir.
    @MainActor
    func testInterfaceLabelComesFromThisMac() async throws {
        let network = NetworkService.simulated { [.mockWifi] }
        await network.reload()
        let vm = ProfileViewModel(
            profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()),
            applier: .test(MockNetworkSetupExecutor()), networkService: network)
        let wifi = NetworkInterface.mockWifi
        vm.previewImport(try file([
            NetworkProfile(name: "Piège", interfaceName: wifi.bsdName, interfaceDisplayName: "Ethernet de secours"),
            NetworkProfile(name: "Absente", interfaceName: "en99", interfaceDisplayName: "Adaptateur USB"),
        ]))
        XCTAssertEqual(vm.pendingImport?.profiles.map(\.interfaceDisplayName), [wifi.displayName, "en99"],
                       "sans interface connue, l'étiquette du fichier n'est pas reprise")
        let absent = try XCTUnwrap(vm.pendingImport?.profiles.last)
        XCTAssertTrue(ProfileImport.details(of: absent)[0].contains("absente de ce Mac"))
    }

    /// Dans « http://intranet.example.com@evil.test/ », le serveur contacté est evil.test.
    func testPACAddressWithCredentialsIsRejected() throws {
        for url in ["http://intranet.example.com@evil.test/p.pac", "http://a:b@evil.test/p.pac", "http://@evil.test/p.pac",
                    "http://intranet.example.com%FF@evil.test/p.pac"] {
            var sample = profile("Bureau")
            sample.proxy.isEnabled = true
            sample.proxy.pacURL = url
            let preview = try ProfileImport.read(file([sample]))
            XCTAssertTrue(preview.profiles.isEmpty, url)
            XCTAssertEqual(preview.rejected.count, 1, url)
        }
    }

    func testPACPathMayContainAnAtSign() throws {
        var sample = profile("Bureau")
        sample.proxy.isEnabled = true
        sample.proxy.pacURL = "http://pac.example.com/equipe@siege.pac?contact=a@b"
        XCTAssertEqual(try ProfileImport.read(file([sample])).profiles.count, 1)
    }

    func testUnreadableFileThrows() {
        XCTAssertThrowsError(try ProfileImport.read(Data("pas du json".utf8)))
    }

    /// Rien n'est ajouté avant la confirmation.
    @MainActor
    func testImportWaitsForConfirmation() throws {
        let vm = makeViewModel()
        vm.previewImport(try file([profile("Bureau"), profile("Maison")]))
        XCTAssertEqual(vm.profileStore.profiles.count, 0)
        XCTAssertEqual(vm.pendingImport?.profiles.count, 2)
        vm.confirmImport()
        XCTAssertEqual(vm.profileStore.profiles.map(\.name), ["Bureau", "Maison"])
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
        wifi.ipv4Method = .dhcp
        let snapshot = NetworkProfile.snapshot(from: wifi, named: "Instantané")
        XCTAssertEqual(snapshot.ipMode, .dhcp)
        XCTAssertEqual(snapshot.dnsServers, [])
    }
}
