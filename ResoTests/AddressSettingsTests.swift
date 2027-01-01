import XCTest
@testable import Reso

// MARK: - Typing

final class AddressSettingsTests: XCTestCase {

    func testStartsFromTheInterface() {
        let settings = AddressSettings(.mockWifi)
        XCTAssertEqual(settings, AddressSettings(address: "192.168.1.42", mask: "255.255.255.0", gateway: "192.168.1.1"))
        XCTAssertTrue(settings.isValid)
        XCTAssertFalse(settings.isGatewayOutsideSubnet)
    }

    func testInvalidValuesAreRefused() {
        XCTAssertFalse(AddressSettings(address: "").isValid, "no address, nothing to apply")
        XCTAssertNil(AddressSettings(address: "").addressError, "an empty field is not a typing error")
        XCTAssertNotNil(AddressSettings(address: "192.168.1").addressError)
        XCTAssertNotNil(AddressSettings(address: "10.0.0.5", mask: "255.0.255.0").maskError)
        XCTAssertNotNil(AddressSettings(address: "10.0.0.5", gateway: "10.0.0.300").gatewayError)
        XCTAssertFalse(AddressSettings(address: "10.0.0.5; rm -rf /").isValid)
    }

    func testOldGatewayIsReportedAfterChangingNetwork() {
        let settings = AddressSettings(address: "10.0.0.5", mask: "255.0.0.0", gateway: "192.168.1.1")
        XCTAssertTrue(settings.isGatewayOutsideSubnet)
        XCTAssertTrue(settings.isValid, "reported, not refused")
    }

    func testVPNAddressCannotBeEdited() {
        var wifi = NetworkInterface.mockWifi
        wifi.ipv4Method = .dhcp
        XCTAssertTrue(wifi.canEditAddress)
        var vpn = NetworkInterface(bsdName: "utun3", displayName: "VPN", type: .vpn, isActive: true, dns: [])
        vpn.ipv4Method = .manual
        XCTAssertFalse(vpn.canEditAddress)
    }
}

// MARK: - Applying

@MainActor
final class SetAddressTests: XCTestCase {

    private let settings = AddressSettings(address: "192.168.1.50", mask: "255.255.255.0", gateway: "192.168.1.1")

    /// The DNS servers of the lease disappear with it: the interface would keep an address without resolving any name.
    func testLeavingDHCPKeepsTheDNSServersInUse() async throws {
        let mock = MockNetworkSetupExecutor()
        let wifi = NetworkInterface.mockWifi
        XCTAssertFalse(wifi.dns.isEmpty)
        try await NetworkApplier.test(mock, configuration: ServiceConfiguration(ipv4: .dhcp))
            .setAddress(settings, for: wifi)
        XCTAssertEqual(mock.capturedCommands.map(\.command), ["-setmanual", "-setdnsservers"])
        XCTAssertEqual(mock.calls(for: "-setmanual").first?.arguments,
                       ["Wi-Fi", "192.168.1.50", "255.255.255.0", "192.168.1.1"])
        XCTAssertEqual(mock.calls(for: "-setdnsservers").first?.arguments, ["Wi-Fi"] + wifi.dns)
        XCTAssertTrue(mock.capturedRollback.contains { $0.subcommand == "-setdhcp" })
    }

    func testDNSServersEnteredByHandAreNotRewritten() async throws {
        for previous in [
            ServiceConfiguration(ipv4: .dhcp, dnsServers: ["9.9.9.9"]),
            ServiceConfiguration(ipv4: .manual(address: "192.168.1.42", mask: "255.255.255.0", router: nil))
        ] {
            let mock = MockNetworkSetupExecutor()
            try await NetworkApplier.test(mock, configuration: previous).setAddress(settings, for: .mockWifi)
            XCTAssertEqual(mock.capturedCommands.map(\.command), ["-setmanual"])
        }
    }

    func testInvalidAddressRunsNothing() async {
        let mock = MockNetworkSetupExecutor()
        do {
            try await NetworkApplier.test(mock).setAddress(AddressSettings(address: "10.0.0"), for: .mockWifi)
            XCTFail("an incomplete address must be refused")
        } catch {}
        XCTAssertTrue(mock.capturedCommands.isEmpty)
    }

    /// The button of this interface, and only this one, shows the action in progress. The failure stays visible.
    func testViewModelReportsTheOperationAndTheFailure() async {
        let mock = MockNetworkSetupExecutor()
        mock.shouldThrow = AppError.invalidProfile("refused")
        let vm = ProfileViewModel(
            profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()),
            applier: .test(mock), networkService: .simulated())
        vm.setAddress(settings, interface: .mockWifi)
        XCTAssertEqual(vm.operation, .setAddress(interface: "en0"))
        for _ in 0..<300 where vm.isApplying { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(vm.operation)
        XCTAssertNotNil(vm.applyError)
    }
}
