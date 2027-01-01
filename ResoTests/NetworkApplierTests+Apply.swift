import XCTest
@testable import Reso

// MARK: - MockNetworkSetupExecutor

final class MockNetworkSetupExecutor: NetworkSetupExecutor, @unchecked Sendable {
    typealias Call = (command: String, arguments: [String])

    /// Commands received, in order.
    var capturedCommands: [Call] = []
    var capturedRollback: [PrivilegedCommand] = []
    /// Number of batches running at the same time (must stay at 1).
    private(set) var maxConcurrentBatches = 0
    private var runningBatches = 0
    /// If not nil, each batch fails with this error.
    var shouldThrow: Error?
    var delay: Duration = .zero

    @MainActor
    func execute(_ commands: [PrivilegedCommand], rollback: [PrivilegedCommand]) async throws {
        runningBatches += 1
        maxConcurrentBatches = max(maxConcurrentBatches, runningBatches)
        defer { runningBatches -= 1 }
        if delay > .zero { try await Task.sleep(for: delay) }
        if let error = shouldThrow { throw error }
        capturedRollback = rollback
        capturedCommands += commands.map { ($0.subcommand, Array($0.arguments.dropFirst())) }
    }

    func hasCommand(_ command: String) -> Bool {
        capturedCommands.contains { $0.command == command }
    }

    func calls(for command: String) -> [Call] {
        capturedCommands.filter { $0.command == command }
    }
}

// MARK: - Helpers

extension NetworkProfile {
    /// Minimal DHCP profile for tests, without real network calls.
    static func testDHCP(interface: String = "Wi-Fi") -> NetworkProfile {
        NetworkProfile(
            name: "Test DHCP",
            interfaceName: "en0",
            interfaceDisplayName: interface
        )
        // ipMode defaults to .dhcp
    }

    /// Minimal valid static IP profile for tests.
    static func testStaticIP(
        ip: String = "192.168.1.42",
        mask: String = "255.255.255.0",
        gateway: String = "192.168.1.1",
        interface: String = "Wi-Fi"
    ) -> NetworkProfile {
        var p = NetworkProfile(
            name: "Test Static",
            interfaceName: "en0",
            interfaceDisplayName: interface
        )
        p.ipMode = .staticIP
        p.ipAddress = ip
        p.subnetMask = mask
        p.gateway = gateway
        return p
    }

    /// Profile with a PAC proxy turned on.
    static func testProxyPAC(
        url: String = "http://proxy.example.com/proxy.pac",
        interface: String = "Wi-Fi"
    ) -> NetworkProfile {
        var p = NetworkProfile(
            name: "Test PAC",
            interfaceName: "en0",
            interfaceDisplayName: interface
        )
        p.proxy.isEnabled = true
        p.proxy.pacURL = url
        return p
    }
}

extension NetworkApplier {
    /// Applier without effect: no real command, no read of the configuration of the machine.
    @MainActor
    static func test(
        _ executor: NetworkSetupExecutor = MockNetworkSetupExecutor(),
        configuration: ServiceConfiguration? = ServiceConfiguration()
    ) -> NetworkApplier {
        NetworkApplier(
            executor: executor,
            readConfiguration: { _ in configuration.map { ("Wi-Fi", $0) } })
    }
}

// MARK: - NetworkApplierApplyTests

@MainActor
final class NetworkApplierApplyTests: XCTestCase {

    // MARK: - DHCP

    func test_apply_dhcp_callsSetDHCP() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        try await applier.apply(.testDHCP())

        XCTAssertTrue(
            mock.hasCommand("-setdhcp"),
            "A DHCP profile must call -setdhcp"
        )
    }

    func test_apply_dhcp_doesNotCallSetManual() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        try await applier.apply(.testDHCP())

        XCTAssertFalse(
            mock.hasCommand("-setmanual"),
            "A DHCP profile must not call -setmanual"
        )
    }

    func test_apply_dhcp_setDHCPArgContainsServiceName() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        try await applier.apply(.testDHCP(interface: "Wi-Fi"))

        let call = mock.calls(for: "-setdhcp").first
        XCTAssertNotNil(call, "-setdhcp must have been called")
        // The first argument is the service name (resolved from the BSD name or displayName)
        XCTAssertFalse(
            call?.arguments.isEmpty ?? true,
            "-setdhcp must receive at least one argument (service name)"
        )
    }

    // MARK: - Static IP

    func test_apply_staticIP_callsSetManual() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        try await applier.apply(.testStaticIP())

        XCTAssertTrue(
            mock.hasCommand("-setmanual"),
            "A static IP profile must call -setmanual"
        )
    }

    func test_apply_staticIP_setManualContainsIPAndMask() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)
        let ip = "10.0.0.5"
        let mask = "255.255.0.0"

        try await applier.apply(.testStaticIP(ip: ip, mask: mask, gateway: ""))

        let call = mock.calls(for: "-setmanual").first
        XCTAssertNotNil(call)
        XCTAssertTrue(
            call?.arguments.contains(ip) ?? false,
            "-setmanual must contain the IP address"
        )
        XCTAssertTrue(
            call?.arguments.contains(mask) ?? false,
            "-setmanual must contain the subnet mask"
        )
    }

    func test_apply_staticIP_setManualContainsGatewayWhenValid() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)
        let gateway = "192.168.1.1"

        try await applier.apply(.testStaticIP(gateway: gateway))

        let call = mock.calls(for: "-setmanual").first
        XCTAssertTrue(
            call?.arguments.contains(gateway) ?? false,
            "-setmanual must include the gateway if it is valid"
        )
    }

    func test_apply_staticIP_invalidIP_throws() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testStaticIP()
        profile.ipAddress = "999.999.999.999"

        await XCTAssertThrowsErrorAsync(try await applier.apply(profile)) { error in
            guard case AppError.invalidProfile = error else {
                XCTFail("Expected AppError.invalidProfile, got \(error)")
                return
            }
        }
        XCTAssertFalse(mock.hasCommand("-setmanual"), "No command may be sent if the IP address is invalid")
    }

    // MARK: - PAC proxy

    func test_apply_proxyPAC_callsSetAutoProxyURL() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        try await applier.apply(.testProxyPAC())

        XCTAssertTrue(
            mock.hasCommand("-setautoproxyurl"),
            "A profile with PAC turned on must call -setautoproxyurl"
        )
    }

    func test_apply_proxyPAC_autoProxyURLArgContainsPACURL() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)
        let pacURL = "http://corp.example.com/proxy.pac"

        try await applier.apply(.testProxyPAC(url: pacURL))

        let call = mock.calls(for: "-setautoproxyurl").first
        XCTAssertTrue(
            call?.arguments.contains(pacURL) ?? false,
            "-setautoproxyurl must include the exact PAC URL"
        )
    }

    func test_apply_proxyDisabled_doesNotCallSetAutoProxyURL() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        // DHCP profile without a proxy
        try await applier.apply(.testDHCP())

        XCTAssertFalse(
            mock.hasCommand("-setautoproxyurl"),
            "Without a proxy turned on, -setautoproxyurl must not be called"
        )
    }

    func test_apply_proxyDisabled_callsDisableAllProxyStates() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        try await applier.apply(.testDHCP())

        // When proxy.isEnabled == false, the three proxy states are turned off
        XCTAssertTrue(mock.hasCommand("-setwebproxystate"))
        XCTAssertTrue(mock.hasCommand("-setsecurewebproxystate"))
        XCTAssertTrue(mock.hasCommand("-setsocksfirewallproxystate"))

        // All with the argument "off"
        let webOff = mock.calls(for: "-setwebproxystate").first
        XCTAssertTrue(webOff?.arguments.contains("off") ?? false)
    }

    // MARK: - Error rethrown from the executor

    func test_apply_executorThrows_propagatesError() async throws {
        let mock = MockNetworkSetupExecutor()
        mock.shouldThrow = AppError.networkApplyError("sudo not found")
        let applier = NetworkApplier.test(mock)

        await XCTAssertThrowsErrorAsync(try await applier.apply(.testDHCP())) { error in
            guard case AppError.networkApplyError = error else {
                XCTFail("Expected AppError.networkApplyError, got \(error)")
                return
            }
        }
    }

    // MARK: - DNS servers

    func test_apply_withDNSServers_callsSetDNSServers() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.dnsServers = ["1.1.1.1", "8.8.8.8"]

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setdnsservers"))
        let call = mock.calls(for: "-setdnsservers").first
        XCTAssertTrue(call?.arguments.contains("1.1.1.1") ?? false)
        XCTAssertTrue(call?.arguments.contains("8.8.8.8") ?? false)
    }

    func test_apply_noDNSServers_clearsPreviousOnes() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.dnsServers = []

        try await applier.apply(profile)

        XCTAssertEqual(mock.calls(for: "-setdnsservers").first?.arguments, ["Wi-Fi", "empty"])
    }

    // MARK: - Search Domains

    func test_apply_withSearchDomains_callsSetSearchDomains() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.searchDomains = ["corp.local", "example.com"]

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setsearchdomains"))
        let call = mock.calls(for: "-setsearchdomains").first
        XCTAssertTrue(call?.arguments.contains("corp.local") ?? false)
        XCTAssertTrue(call?.arguments.contains("example.com") ?? false)
    }

    func test_apply_noSearchDomains_callsSetSearchDomainsEmpty() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.searchDomains = []

        try await applier.apply(profile)

        // Without search domains, networksetup expects the keyword "empty" to clear the list
        let call = mock.calls(for: "-setsearchdomains").first
        XCTAssertNotNil(call, "-setsearchdomains must always be called")
        XCTAssertTrue(call?.arguments.contains("empty") ?? false, "-setsearchdomains must pass 'empty' when the list is empty")
    }

    // MARK: - IPv6

    func test_apply_ipv6Automatic_callsSetV6Automatic() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.ipv6Mode = .automatic

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setv6automatic"), "Automatic IPv6 must call -setv6automatic")
    }

    func test_apply_ipv6Disabled_callsSetV6Off() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.ipv6Mode = .disabled

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setv6off"), "Disabled IPv6 must call -setv6off")
    }

    func test_apply_ipv6Manual_callsSetV6ManualWithArgs() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.ipv6Mode = .manual
        profile.ipv6Address = "2001:db8::1"
        profile.ipv6PrefixLength = "64"

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setv6manual"), "Manual IPv6 must call -setv6manual")
        let call = mock.calls(for: "-setv6manual").first
        XCTAssertTrue(call?.arguments.contains("2001:db8::1") ?? false, "-setv6manual must contain the IPv6 address")
        XCTAssertTrue(call?.arguments.contains("64") ?? false, "-setv6manual must contain the prefix")
    }

    func test_apply_ipv6Manual_invalidAddress_throws() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.ipv6Mode = .manual
        profile.ipv6Address = "not-an-ipv6"
        profile.ipv6PrefixLength = "64"

        await XCTAssertThrowsErrorAsync(try await applier.apply(profile)) { error in
            guard case AppError.invalidProfile = error else {
                XCTFail("Expected AppError.invalidProfile for an invalid IPv6 address, got \(error)")
                return
            }
        }
        XCTAssertFalse(mock.hasCommand("-setv6manual"))
    }

    func test_apply_ipv6Manual_invalidPrefixLength_throws() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.ipv6Mode = .manual
        profile.ipv6Address = "2001:db8::1"
        profile.ipv6PrefixLength = "999"

        await XCTAssertThrowsErrorAsync(try await applier.apply(profile)) { error in
            guard case AppError.invalidProfile = error else {
                XCTFail("Expected AppError.invalidProfile for an invalid IPv6 prefix, got \(error)")
                return
            }
        }
    }

    // MARK: - Static IP, invalid subnet mask

    func test_apply_staticIP_invalidMask_throws() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testStaticIP()
        profile.subnetMask = "not-a-mask"

        await XCTAssertThrowsErrorAsync(try await applier.apply(profile)) { error in
            guard case AppError.invalidProfile = error else {
                XCTFail("Expected AppError.invalidProfile for an invalid subnet mask, got \(error)")
                return
            }
        }
        XCTAssertFalse(mock.hasCommand("-setmanual"), "No command may be sent if the subnet mask is invalid")
    }

    // MARK: - Manual HTTP / HTTPS / SOCKS proxy

    func test_apply_proxyHTTP_callsSetWebProxy() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.proxy.isEnabled = true
        profile.proxy.httpHost = "proxy.corp.local"
        profile.proxy.httpPort = "8080"

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setwebproxy"), "A configured HTTP proxy must call -setwebproxy")
        let call = mock.calls(for: "-setwebproxy").first
        XCTAssertTrue(call?.arguments.contains("proxy.corp.local") ?? false)
        XCTAssertTrue(call?.arguments.contains("8080") ?? false)
    }

    func test_apply_proxyHTTPS_callsSetSecureWebProxy() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.proxy.isEnabled = true
        profile.proxy.httpsReusesHTTP = false
        profile.proxy.httpsHost = "secure.corp.local"
        profile.proxy.httpsPort = "8443"

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setsecurewebproxy"), "A configured HTTPS proxy must call -setsecurewebproxy")
        let call = mock.calls(for: "-setsecurewebproxy").first
        XCTAssertTrue(call?.arguments.contains("secure.corp.local") ?? false)
        XCTAssertTrue(call?.arguments.contains("8443") ?? false)
    }

    func test_apply_proxySOCKS_callsSetSocksFirewallProxy() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.proxy.isEnabled = true
        profile.proxy.socksHost = "socks.corp.local"
        profile.proxy.socksPort = "1080"

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setsocksfirewallproxy"), "A configured SOCKS proxy must call -setsocksfirewallproxy")
        let call = mock.calls(for: "-setsocksfirewallproxy").first
        XCTAssertTrue(call?.arguments.contains("socks.corp.local") ?? false)
        XCTAssertTrue(call?.arguments.contains("1080") ?? false)
    }

    func test_apply_proxyBypassDomains_callsSetProxyBypassDomains() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.proxy.isEnabled = true
        profile.proxy.bypassDomains = "*.local, 192.168.0.0/16"

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setproxybypassdomains"), "Bypass domains must call -setproxybypassdomains")
        let call = mock.calls(for: "-setproxybypassdomains").first
        XCTAssertTrue(call?.arguments.contains("*.local") ?? false)
    }

    // MARK: - Single batch, rollback

    func test_apply_sendsOneBatchWithRollback() async throws {
        let mock = MockNetworkSetupExecutor()
        let previous = ServiceConfiguration(ipv4: .manual(address: "10.0.0.5", mask: "255.0.0.0", router: nil))
        try await NetworkApplier.test(mock, configuration: previous).apply(.testDHCP())
        XCTAssertEqual(mock.capturedRollback.first?.arguments, ["-setmanual", "Wi-Fi", "10.0.0.5", "255.0.0.0"])
    }

    func test_apply_unknownInterface_isReportedBeforeRunning() async throws {
        let mock = MockNetworkSetupExecutor()
        await XCTAssertThrowsErrorAsync(
            try await NetworkApplier.test(mock, configuration: nil).apply(.testDHCP())) { error in
            XCTAssertTrue(error.localizedDescription.contains("en0"), error.localizedDescription)
        }
        XCTAssertTrue(mock.capturedCommands.isEmpty)
    }

    // MARK: - Simultaneous applications

    func test_apply_isSerialized() async throws {
        let mock = MockNetworkSetupExecutor()
        mock.delay = .milliseconds(30)
        let applier = NetworkApplier.test(mock)
        async let first: Void = applier.apply(.testDHCP())
        async let second: Void = applier.apply(.testStaticIP())
        async let third: Void = applier.flushDNS()
        _ = try await (first, second, third)
        XCTAssertEqual(mock.maxConcurrentBatches, 1)
    }

    func test_apply_failureDoesNotBlockTheNextOne() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)
        mock.shouldThrow = AppError.networkApplyError("refus")
        await XCTAssertThrowsErrorAsync(try await applier.apply(.testDHCP()))
        mock.shouldThrow = nil
        try await applier.apply(.testDHCP())
        XCTAssertTrue(mock.hasCommand("-setdhcp"))
    }

    func test_apply_cancelledWhileWaiting_neverRuns() async throws {
        let mock = MockNetworkSetupExecutor()
        mock.delay = .milliseconds(80)
        let applier = NetworkApplier.test(mock)
        let first = Task { try await applier.apply(.testDHCP()) }
        try await Task.sleep(for: .milliseconds(20))
        let second = Task { try await applier.apply(.testStaticIP()) }
        try await Task.sleep(for: .milliseconds(10))
        second.cancel()
        try await first.value
        await XCTAssertThrowsErrorAsync(try await second.value) { XCTAssertTrue($0 is CancellationError, "\($0)") }
        XCTAssertFalse(mock.hasCommand("-setmanual"))
    }

    /// Once started, an application runs to the end: interrupting it would leave a mixed state.
    func test_apply_cancelledWhileRunning_completes() async throws {
        let mock = MockNetworkSetupExecutor()
        mock.delay = .milliseconds(80)
        let applier = NetworkApplier.test(mock)
        let task = Task { try await applier.apply(.testDHCP()) }
        try await Task.sleep(for: .milliseconds(30))
        task.cancel()
        try await task.value
        XCTAssertTrue(mock.hasCommand("-setdhcp"))
    }

    // MARK: - DHCP Renew

    func test_renewDHCP_callsSetDHCP() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        let iface = NetworkInterface(
            bsdName: "en0",
            displayName: "Wi-Fi",
            type: .wifi,
            isActive: true,
            ipv4Address: nil,
            subnetMask: nil,
            gateway: nil,
            macAddress: nil,
            dns: [],
            ssid: nil,
            ipv6Address: nil
        )

        try await applier.renewDHCP(for: iface)

        XCTAssertTrue(mock.hasCommand("-setdhcp"), "renewDHCP must call -setdhcp")
    }
}

// MARK: - XCTest async helper

/// Asserts that an async closure throws an error.
/// Runs in the isolation of the caller: nothing crosses to another thread.
func XCTAssertThrowsErrorAsync<T>(
    isolation: isolated (any Actor)? = #isolation,
    _ expression: @autoclosure () async throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line,
    _ errorHandler: (_ error: Error) -> Void = { _ in }
) async {
    do {
        _ = try await expression()
        XCTFail(message().isEmpty ? "Expected an error, but none was thrown" : message(), file: file, line: line)
    } catch {
        errorHandler(error)
    }
}
