import XCTest
@testable import Reso

// MARK: - NetworkCommandPlanner Tests

final class NetworkCommandPlannerTests: XCTestCase {

    private func plan(_ profile: NetworkProfile) throws -> [[String]] {
        try NetworkCommandPlanner.commands(for: profile, service: "Wi-Fi").map(\.arguments)
    }

    // MARK: - Resetting what the profile does not define

    func testDHCPProfileClearsEverythingLeftByThePreviousOne() throws {
        XCTAssertEqual(try plan(.testDHCP()), [
            ["-setdhcp", "Wi-Fi"],
            ["-setdnsservers", "Wi-Fi", "empty"],
            ["-setsearchdomains", "Wi-Fi", "empty"],
            ["-setv6automatic", "Wi-Fi"],
            ["-setwebproxystate", "Wi-Fi", "off"],
            ["-setsecurewebproxystate", "Wi-Fi", "off"],
            ["-setsocksfirewallproxystate", "Wi-Fi", "off"],
            ["-setautoproxystate", "Wi-Fi", "off"],
        ])
    }

    func testProxyWithoutPACTurnsThePreviousPACOff() throws {
        var profile = NetworkProfile.testDHCP()
        profile.proxy = ProxyConfig(isEnabled: true, httpHost: "proxy.local", httpPort: "8080")
        XCTAssertTrue(try plan(profile).contains(["-setautoproxystate", "Wi-Fi", "off"]))
        XCTAssertTrue(try plan(profile).contains(["-setproxybypassdomains", "Wi-Fi", "Empty"]))
    }

    // MARK: - Arguments

    /// The last argument is "authenticated": "on" would require a user name and a password.
    func testProxiesAreNotDeclaredAuthenticated() throws {
        var profile = NetworkProfile.testDHCP()
        profile.proxy = ProxyConfig(
            isEnabled: true, httpHost: "proxy.local", httpPort: "8080", socksHost: "socks.local", socksPort: "1080")
        let commands = try plan(profile)
        XCTAssertTrue(commands.contains(["-setwebproxy", "Wi-Fi", "proxy.local", "8080", "off"]))
        XCTAssertTrue(commands.contains(["-setsecurewebproxy", "Wi-Fi", "proxy.local", "8080", "off"]))
        XCTAssertTrue(commands.contains(["-setsocksfirewallproxy", "Wi-Fi", "socks.local", "1080", "off"]))
    }

    func testStaticIPWithoutGatewayOmitsIt() throws {
        XCTAssertEqual(
            try plan(.testStaticIP(ip: "10.0.0.5", mask: "255.255.0.0", gateway: "")).first,
            ["-setmanual", "Wi-Fi", "10.0.0.5", "255.255.0.0"])
    }

    func testIPv6DNSServersAreKept() throws {
        var profile = NetworkProfile.testDHCP()
        profile.dnsServers = ["1.1.1.1", "2606:4700:4700::1111", "9.9.9.9"]
        XCTAssertTrue(try plan(profile).contains(
            ["-setdnsservers", "Wi-Fi", "1.1.1.1", "2606:4700:4700::1111", "9.9.9.9"]))
    }

    // MARK: - All or nothing

    private func assertRejected(
        _ message: String, file: StaticString = #filePath, line: UInt = #line, _ change: (inout NetworkProfile) -> Void
    ) {
        var profile = NetworkProfile.testStaticIP()
        change(&profile)
        XCTAssertThrowsError(try plan(profile), message, file: file, line: line) { error in
            guard case AppError.invalidProfile = error else {
                return XCTFail("Expected invalidProfile, got \(error)", file: file, line: line)
            }
        }
    }

    /// A wrong value must be reported, never silently ignored.
    func testInvalidValuesRejectTheWholeProfile() {
        assertRejected("empty IP address") { $0.ipAddress = "" }
        assertRejected("IP") { $0.ipAddress = "10.0.0" }
        assertRejected("non-contiguous subnet mask") { $0.subnetMask = "255.0.255.0" }
        assertRejected("zero subnet mask") { $0.subnetMask = "0.0.0.0" }
        assertRejected("gateway") { $0.gateway = "192.168.1.999" }
        assertRejected("DNS") { $0.dnsServers = ["1.1.1.1", "not-an-ip"] }
        assertRejected("domaine") { $0.searchDomains = ["../etc"] }
        assertRejected("IPv6") { $0.ipv6Mode = .manual; $0.ipv6Address = "zz::1" }
        assertRejected("proxy port") { $0.proxy = ProxyConfig(isEnabled: true, httpHost: "a.b", httpPort: "99999") }
        assertRejected("proxy host") { $0.proxy = ProxyConfig(isEnabled: true, httpHost: "a b", httpPort: "80") }
        assertRejected("PAC") { $0.proxy = ProxyConfig(isEnabled: true, pacURL: "file:///etc/passwd") }
        assertRejected("bypass") { $0.proxy = ProxyConfig(isEnabled: true, bypassDomains: "**") }
    }

    func testDisabledProxyFieldsAreNotBlocking() {
        var profile = NetworkProfile.testDHCP()
        profile.proxy = ProxyConfig(isEnabled: false, httpHost: "proxy.local", httpPort: "")
        XCTAssertNoThrow(try plan(profile))
    }

    // MARK: - Rollback

    private let office = ServiceConfiguration(
        ipv4: .manual(address: "10.0.0.5", mask: "255.255.255.0", router: "10.0.0.1"),
        ipv6: .off,
        dnsServers: ["10.0.0.2"],
        searchDomains: ["corp.local"],
        webProxy: .init(host: "proxy.corp", port: 3128),
        pacURL: "http://corp/proxy.pac"
    )

    func testRollbackRestoresThePreviousConfiguration() throws {
        let applied = try NetworkCommandPlanner.commands(for: .testDHCP(), service: "Wi-Fi")
        let commands = NetworkCommandPlanner
            .commands(restoring: office, service: "Wi-Fi", undoing: applied).map(\.arguments)
        XCTAssertEqual(commands, [
            ["-setmanual", "Wi-Fi", "10.0.0.5", "255.255.255.0", "10.0.0.1"],
            ["-setdnsservers", "Wi-Fi", "10.0.0.2"],
            ["-setsearchdomains", "Wi-Fi", "corp.local"],
            ["-setv6off", "Wi-Fi"],
            // The host was not changed: turning it back on also keeps the authentication.
            ["-setwebproxystate", "Wi-Fi", "on"],
            ["-setsecurewebproxystate", "Wi-Fi", "off"],
            ["-setsocksfirewallproxystate", "Wi-Fi", "off"],
            ["-setautoproxystate", "Wi-Fi", "on"],
        ])
    }

    func testRollbackRestoresAReplacedProxyHost() throws {
        var profile = NetworkProfile.testDHCP()
        profile.proxy = ProxyConfig(isEnabled: true, httpHost: "autre.local", httpPort: "8080")
        let applied = try NetworkCommandPlanner.commands(for: profile, service: "Wi-Fi")
        let commands = NetworkCommandPlanner
            .commands(restoring: office, service: "Wi-Fi", undoing: applied).map(\.arguments)
        XCTAssertTrue(commands.contains(["-setwebproxy", "Wi-Fi", "proxy.corp", "3128", "off"]))
        XCTAssertTrue(commands.contains(["-setproxybypassdomains", "Wi-Fi", "Empty"]))
    }

    func testRollbackLeavesUnmanagedModesAlone() throws {
        let applied = try NetworkCommandPlanner.commands(for: .testDHCP(), service: "Wi-Fi")
        let commands = NetworkCommandPlanner.commands(
            restoring: ServiceConfiguration(ipv4: .other("PPP"), ipv6: .other("6to4")),
            service: "Wi-Fi", undoing: applied)
        XCTAssertFalse(commands.contains { ["-setdhcp", "-setmanual", "-setv6off"].contains($0.subcommand) })
    }
}

// MARK: - ServiceConfiguration Tests

final class ServiceConfigurationTests: XCTestCase {

    func testReadsDHCPService() {
        let config = ServiceConfiguration(
            ipv4: ["ConfigMethod": "DHCP"], ipv6: ["ConfigMethod": "Automatic"], dns: [:], proxies: [:])
        XCTAssertEqual(config, ServiceConfiguration(ipv4: .dhcp, ipv6: .automatic))
    }

    func testReadsManualServiceWithProxies() {
        let config = ServiceConfiguration(
            ipv4: ["ConfigMethod": "Manual", "Addresses": ["10.0.0.5"], "SubnetMasks": ["255.255.255.0"], "Router": "10.0.0.1"],
            ipv6: nil,
            dns: ["ServerAddresses": ["10.0.0.2"], "SearchDomains": ["corp.local"]],
            proxies: [
                "HTTPEnable": 1, "HTTPProxy": "proxy.corp", "HTTPPort": 3128,
                "HTTPSEnable": 0, "HTTPSProxy": "old.corp", "HTTPSPort": 1,
                "ProxyAutoConfigEnable": 1, "ProxyAutoConfigURLString": "http://corp/proxy.pac",
                "ExceptionsList": ["*.local"],
            ])
        XCTAssertEqual(config.ipv4, .manual(address: "10.0.0.5", mask: "255.255.255.0", router: "10.0.0.1"))
        XCTAssertEqual(config.ipv6, .off)
        XCTAssertEqual(config.dnsServers, ["10.0.0.2"])
        XCTAssertEqual(config.webProxy, .init(host: "proxy.corp", port: 3128))
        XCTAssertNil(config.secureWebProxy, "A disabled proxy is not active")
        XCTAssertEqual(config.pacURL, "http://corp/proxy.pac")
        XCTAssertEqual(config.bypassDomains, ["*.local"])
    }

    func testUnknownInterfaceHasNoService() {
        XCTAssertNil(ServiceConfigurationReader.read(bsdName: "zz999"))
    }
}
