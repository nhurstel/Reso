import XCTest
@testable import Reso

// MARK: - ProfileFormViewModelTests
// Purely synchronous tests: no network calls, no files.

@MainActor
final class ProfileFormViewModelTests: XCTestCase {

    // MARK: - buildProfile(): trims spaces in the name

    func test_buildProfile_trimsWhitespaceFromName() {
        let vm = ProfileFormViewModel()
        vm.name = "  Office  "
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"

        let profile = vm.buildProfile()

        XCTAssertEqual(profile.name, "Office", "buildProfile() must trim the spaces of the name")
    }

    func test_buildProfile_preservesInternalSpacesInName() {
        let vm = ProfileFormViewModel()
        vm.name = "My Office Network"
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"

        let profile = vm.buildProfile()

        XCTAssertEqual(profile.name, "My Office Network")
    }

    // MARK: - buildProfile(): keeps existingId

    func test_buildProfile_newProfile_generatesNewId() {
        let vm = ProfileFormViewModel(editing: nil)
        vm.name = "New"
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"

        let profile = vm.buildProfile()

        XCTAssertNil(vm.existingId, "No existingId for a new profile")
        XCTAssertNotNil(profile.id)
    }

    func test_buildProfile_editingProfile_preservesExistingId() {
        var existing = NetworkProfile(name: "Existing", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        existing.id = UUID()
        let originalId = existing.id

        let vm = ProfileFormViewModel(editing: existing)
        vm.name = "Existing, edited"

        let profile = vm.buildProfile()

        XCTAssertEqual(vm.existingId, originalId,
                       "existingId must match the ID of the edited profile")
        XCTAssertEqual(profile.id, originalId,
                       "buildProfile() must reuse the existing ID")
    }

    // MARK: - buildProfile(): interface fields

    func test_buildProfile_copiesInterfaceFields() {
        let vm = ProfileFormViewModel()
        vm.name = "Test"
        vm.selectedInterfaceName = "en1"
        vm.selectedInterfaceDisplayName = "Ethernet"
        vm.ipMode = .dhcp

        let profile = vm.buildProfile()

        XCTAssertEqual(profile.interfaceName, "en1")
        XCTAssertEqual(profile.interfaceDisplayName, "Ethernet")
        XCTAssertEqual(profile.ipMode, .dhcp)
    }

    // MARK: - buildProfile(): DNS list construction

    func test_buildProfile_dns1OnlyFilledCorrectly() {
        let vm = ProfileFormViewModel()
        vm.name = "DNS Test"
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"
        vm.dns1 = "1.1.1.1"
        vm.dns2 = ""

        let profile = vm.buildProfile()

        XCTAssertEqual(profile.dnsServers, ["1.1.1.1"])
    }

    func test_buildProfile_bothDNSsFilledCorrectly() {
        let vm = ProfileFormViewModel()
        vm.name = "DNS Test"
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"
        vm.dns1 = "8.8.8.8"
        vm.dns2 = "8.8.4.4"

        let profile = vm.buildProfile()

        XCTAssertEqual(profile.dnsServers, ["8.8.8.8", "8.8.4.4"])
    }

    /// A mistyped server used to be removed without warning: it must prevent saving.
    func test_invalidDNSIsReported() {
        let vm = ProfileFormViewModel()
        vm.name = "DNS Test"
        vm.selectedInterfaceName = "en0"
        vm.dns1 = "not-an-ip"
        vm.dns2 = "8.8.4.4"

        XCTAssertFalse(vm.isValid)
        XCTAssertNotNil(vm.dnsError(at: 0))
        XCTAssertNil(vm.dnsError(at: 1))
    }

    // MARK: - buildProfile(): searchDomains

    func test_buildProfile_searchDomainsAreSplitAndTrimmed() {
        let vm = ProfileFormViewModel()
        vm.name = "Domains"
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"
        vm.searchDomains = " corp.local , example.com , "

        let profile = vm.buildProfile()

        XCTAssertEqual(profile.searchDomains, ["corp.local", "example.com"])
    }

    // MARK: - buildProfile(): autoSwitchSSIDs

    func test_buildProfile_autoSwitchSSIDsAreSplitAndTrimmed() {
        let vm = ProfileFormViewModel()
        vm.name = "AutoSwitch"
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"
        vm.isAutoSwitchEnabled = true
        vm.autoSwitchSSIDsText = "MyWifi , CaféWifi , "

        let profile = vm.buildProfile()

        XCTAssertTrue(profile.isAutoSwitchEnabled)
        XCTAssertEqual(profile.autoSwitchSSIDs, ["MyWifi", "CaféWifi"])
    }

    // MARK: - populate(from: NetworkInterface)

    func test_populate_fromActiveInterface_setsStaticIPMode() {
        let vm = ProfileFormViewModel()
        let iface = NetworkInterface.mockWifi // isActive=true, ip="192.168.1.42"

        vm.populate(from: iface)

        XCTAssertEqual(vm.selectedInterfaceName, "en0")
        XCTAssertEqual(vm.selectedInterfaceDisplayName, "Wi-Fi")
        XCTAssertEqual(vm.ipMode, .staticIP,
                       "Active interface with an IP address → static mode")
        XCTAssertEqual(vm.ipAddress, "192.168.1.42")
        XCTAssertEqual(vm.subnetMask, "255.255.255.0")
        XCTAssertEqual(vm.gateway, "192.168.1.1")
    }

    func test_populate_fromActiveInterface_copiesDNS() {
        let vm = ProfileFormViewModel()
        let iface = NetworkInterface.mockWifi // dns: ["1.1.1.1", "8.8.8.8"]

        vm.populate(from: iface)

        XCTAssertEqual(vm.dns1, "1.1.1.1")
        XCTAssertEqual(vm.dns2, "8.8.8.8")
    }

    func test_populate_fromInactiveInterface_keepsDHCPMode() {
        let vm = ProfileFormViewModel()
        let iface = NetworkInterface.mockEthernet // isActive=false, ipv4Address=nil

        vm.populate(from: iface)

        XCTAssertEqual(vm.selectedInterfaceName, "en1")
        XCTAssertEqual(vm.selectedInterfaceDisplayName, "Ethernet")
        // No IP address → the mode does not switch to staticIP
        XCTAssertEqual(vm.ipMode, .dhcp,
                       "Inactive interface without an IP address → DHCP mode kept")
        XCTAssertTrue(vm.ipAddress.isEmpty)
    }

    func test_populate_fromInterface_noDNS_keepsEmptyDNS() {
        let vm = ProfileFormViewModel()
        let iface = NetworkInterface.mockEthernet // dns: []

        vm.populate(from: iface)

        XCTAssertTrue(vm.dns1.isEmpty)
        XCTAssertTrue(vm.dns2.isEmpty)
    }

    func test_populate_fromInterface_singleDNS_onlyFillsDNS1() {
        let vm = ProfileFormViewModel()
        let iface = NetworkInterface.mockWifi
        // Create again with a single DNS server
        let singleDNSIface = NetworkInterface(
            bsdName: iface.bsdName,
            displayName: iface.displayName,
            type: iface.type,
            isActive: iface.isActive,
            ipv4Address: iface.ipv4Address,
            subnetMask: iface.subnetMask,
            gateway: iface.gateway,
            macAddress: iface.macAddress,
            dns: ["9.9.9.9"]
        )

        vm.populate(from: singleDNSIface)

        XCTAssertEqual(vm.dns1, "9.9.9.9")
        XCTAssertTrue(vm.dns2.isEmpty, "dns2 must stay empty if there is a single DNS server")
    }

    // MARK: - isValid after populate

    func test_isValid_afterPopulateFromActiveInterface() {
        let vm = ProfileFormViewModel()
        vm.populate(from: NetworkInterface.mockWifi)
        vm.name = "Wi-Fi profile"

        XCTAssertTrue(vm.isValid,
                      "After populate() from an active interface and a name, the form must be valid")
    }

    // MARK: - Proxy trimming in buildProfile

    func test_buildProfile_proxyFieldsAreTrimmed() {
        let vm = ProfileFormViewModel()
        vm.name = "Proxy"
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"
        vm.proxyEnabled = true
        vm.proxyHTTPHost = "  proxy.local  "
        vm.proxyHTTPPort = " 8080 "

        let profile = vm.buildProfile()

        XCTAssertEqual(profile.proxy.httpHost, "proxy.local")
        XCTAssertEqual(profile.proxy.httpPort, "8080")
    }

    // MARK: - Editing without loss

    private func fullProfile() -> NetworkProfile {
        var profile = NetworkProfile(name: "Office", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        profile.isFavorite = true
        profile.autoSwitchPriority = 7
        profile.createdAt = Date(timeIntervalSince1970: 1_000)
        profile.dnsServers = ["1.1.1.1", "2606:4700:4700::1111", "9.9.9.9"]
        return profile
    }

    func test_editingKeepsEverythingTheFormDoesNotShow() {
        let original = fullProfile()
        let vm = ProfileFormViewModel(editing: original)
        vm.name = "Office 2"

        var expected = original
        expected.name = "Office 2"
        var built = vm.buildProfile()
        built.updatedAt = expected.updatedAt
        XCTAssertEqual(built, expected)
        XCTAssertTrue(vm.isValid)
    }

    func test_dnsListCanGrowAndShrink() {
        let vm = ProfileFormViewModel(editing: fullProfile())
        XCTAssertEqual(vm.dnsServers.count, 3)
        vm.addDNSServer()
        vm.dnsServers[3] = " 8.8.8.8 "
        vm.removeDNSServer(at: 0)
        XCTAssertEqual(vm.buildProfile().dnsServers, ["2606:4700:4700::1111", "9.9.9.9", "8.8.8.8"])
    }

    // MARK: - Immediate validation

    private func staticForm(ip: String) -> ProfileFormViewModel {
        let vm = ProfileFormViewModel()
        vm.name = "Fixed"
        vm.selectedInterfaceName = "en0"
        vm.ipMode = .staticIP
        vm.ipAddress = ip
        return vm
    }

    func test_staticModeRequiresAnAddress() {
        let vm = staticForm(ip: "")
        XCTAssertFalse(vm.isValid)
        XCTAssertNil(vm.ipError, "empty field: no red error before typing")
        XCTAssertFalse(vm.problems.isEmpty)
        vm.ipAddress = "10.0.0.5"
        XCTAssertTrue(vm.isValid)
    }

    /// The error used to appear after 300 ms only: a quick click saved a wrong address.
    func test_invalidAddressIsRefusedImmediately() {
        let vm = staticForm(ip: "10.0.0.999")
        XCTAssertNotNil(vm.ipError)
        XCTAssertFalse(vm.isValid)
    }

    func test_invalidMaskIsRefused() {
        let vm = staticForm(ip: "10.0.0.5")
        vm.subnetMask = "255.0.255.0"
        XCTAssertNotNil(vm.maskError)
        XCTAssertFalse(vm.isValid)
    }

    // MARK: - DHCP interface

    /// Copying a DHCP interface used to freeze the leased address as a fixed one.
    func test_populateFromDHCPInterfaceStaysDHCP() {
        var iface = NetworkInterface.mockWifi
        iface.ipv4Method = .dhcp
        iface.configuration = ServiceConfiguration(ipv4: .dhcp, dnsServers: ["9.9.9.9"])
        let vm = ProfileFormViewModel()
        vm.populate(from: iface)
        XCTAssertEqual(vm.ipMode, .dhcp)
        XCTAssertEqual(vm.buildProfile().dnsServers, ["9.9.9.9"])
    }
}
