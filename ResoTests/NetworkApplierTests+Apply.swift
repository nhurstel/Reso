import XCTest
@testable import Reso

// MARK: - MockNetworkSetupExecutor

final class MockNetworkSetupExecutor: NetworkSetupExecutor, @unchecked Sendable {
    typealias Call = (command: String, arguments: [String], mode: ExecutionMode)

    /// Commandes reçues, dans l'ordre.
    var capturedCommands: [Call] = []
    var capturedRollback: [PrivilegedCommand] = []
    /// Nombre de lots en cours au même moment (doit rester à 1).
    private(set) var maxConcurrentBatches = 0
    private var runningBatches = 0
    /// Si non nil, chaque lot échoue avec cette erreur.
    var shouldThrow: Error?
    var delay: Duration = .zero

    @MainActor
    func execute(_ commands: [PrivilegedCommand], rollback: [PrivilegedCommand], mode: ExecutionMode) async throws {
        runningBatches += 1
        maxConcurrentBatches = max(maxConcurrentBatches, runningBatches)
        defer { runningBatches -= 1 }
        if delay > .zero { try await Task.sleep(for: delay) }
        if let error = shouldThrow { throw error }
        capturedRollback = rollback
        capturedCommands += commands.map { ($0.subcommand, Array($0.arguments.dropFirst()), mode) }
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
    /// Profil DHCP minimal pour les tests — pas d'appels réseau réels.
    static func testDHCP(interface: String = "Wi-Fi") -> NetworkProfile {
        NetworkProfile(
            name: "Test DHCP",
            interfaceName: "en0",
            interfaceDisplayName: interface
        )
        // ipMode defaults to .dhcp
    }

    /// Profil IP statique minimal valide pour les tests.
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

    /// Profil avec proxy PAC activé.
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
    /// Applier sans effet : ni commande réelle, ni lecture de la configuration de la machine.
    @MainActor
    static func test(
        _ executor: NetworkSetupExecutor = MockNetworkSetupExecutor(),
        configuration: ServiceConfiguration? = ServiceConfiguration(),
        quickAccess: QuickAccessStatus = .notInstalled
    ) -> NetworkApplier {
        NetworkApplier(
            executor: executor,
            readConfiguration: { _ in configuration.map { ("Wi-Fi", $0) } },
            quickAccess: .fixed(quickAccess))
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
            "Un profil DHCP doit appeler -setdhcp"
        )
    }

    func test_apply_dhcp_doesNotCallSetManual() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        try await applier.apply(.testDHCP())

        XCTAssertFalse(
            mock.hasCommand("-setmanual"),
            "Un profil DHCP ne doit pas appeler -setmanual"
        )
    }

    func test_apply_dhcp_setDHCPArgContainsServiceName() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        try await applier.apply(.testDHCP(interface: "Wi-Fi"))

        let call = mock.calls(for: "-setdhcp").first
        XCTAssertNotNil(call, "-setdhcp doit avoir été appelé")
        // Le premier argument est le service name (résolu depuis le BSD name ou le displayName)
        XCTAssertFalse(
            call?.arguments.isEmpty ?? true,
            "-setdhcp doit recevoir au moins un argument (service name)"
        )
    }

    // MARK: - IP statique

    func test_apply_staticIP_callsSetManual() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        try await applier.apply(.testStaticIP())

        XCTAssertTrue(
            mock.hasCommand("-setmanual"),
            "Un profil IP statique doit appeler -setmanual"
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
            "-setmanual doit contenir l'adresse IP"
        )
        XCTAssertTrue(
            call?.arguments.contains(mask) ?? false,
            "-setmanual doit contenir le masque de sous-réseau"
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
            "-setmanual doit inclure la gateway si elle est valide"
        )
    }

    func test_apply_staticIP_invalidIP_throws() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testStaticIP()
        profile.ipAddress = "999.999.999.999"

        await XCTAssertThrowsErrorAsync(try await applier.apply(profile)) { error in
            guard case AppError.invalidProfile = error else {
                XCTFail("Attendu AppError.invalidProfile, reçu \(error)")
                return
            }
        }
        XCTAssertFalse(mock.hasCommand("-setmanual"), "Aucune commande ne doit être envoyée si l'IP est invalide")
    }

    // MARK: - Proxy PAC

    func test_apply_proxyPAC_callsSetAutoProxyURL() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        try await applier.apply(.testProxyPAC())

        XCTAssertTrue(
            mock.hasCommand("-setautoproxyurl"),
            "Un profil avec PAC activé doit appeler -setautoproxyurl"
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
            "-setautoproxyurl doit inclure l'URL PAC exacte"
        )
    }

    func test_apply_proxyDisabled_doesNotCallSetAutoProxyURL() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        // Profil DHCP sans proxy
        try await applier.apply(.testDHCP())

        XCTAssertFalse(
            mock.hasCommand("-setautoproxyurl"),
            "Sans proxy activé, -setautoproxyurl ne doit pas être appelé"
        )
    }

    func test_apply_proxyDisabled_callsDisableAllProxyStates() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        try await applier.apply(.testDHCP())

        // Quand proxy.isEnabled == false, les trois états proxy sont coupés
        XCTAssertTrue(mock.hasCommand("-setwebproxystate"))
        XCTAssertTrue(mock.hasCommand("-setsecurewebproxystate"))
        XCTAssertTrue(mock.hasCommand("-setsocksfirewallproxystate"))

        // Tous avec argument "off"
        let webOff = mock.calls(for: "-setwebproxystate").first
        XCTAssertTrue(webOff?.arguments.contains("off") ?? false)
    }

    // MARK: - Erreur propagée depuis l'executor

    func test_apply_executorThrows_propagatesError() async throws {
        let mock = MockNetworkSetupExecutor()
        mock.shouldThrow = AppError.networkApplyError("sudo introuvable")
        let applier = NetworkApplier.test(mock)

        await XCTAssertThrowsErrorAsync(try await applier.apply(.testDHCP())) { error in
            guard case AppError.networkApplyError = error else {
                XCTFail("Attendu AppError.networkApplyError, reçu \(error)")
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

        // Sans search domains, networksetup attend le mot-clé "empty" pour vider la liste
        let call = mock.calls(for: "-setsearchdomains").first
        XCTAssertNotNil(call, "-setsearchdomains doit toujours être appelé")
        XCTAssertTrue(call?.arguments.contains("empty") ?? false, "-setsearchdomains doit passer 'empty' quand la liste est vide")
    }

    // MARK: - IPv6

    func test_apply_ipv6Automatic_callsSetV6Automatic() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.ipv6Mode = .automatic

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setv6automatic"), "IPv6 automatique doit appeler -setv6automatic")
    }

    func test_apply_ipv6Disabled_callsSetV6Off() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.ipv6Mode = .disabled

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setv6off"), "IPv6 désactivé doit appeler -setv6off")
    }

    func test_apply_ipv6Manual_callsSetV6ManualWithArgs() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.ipv6Mode = .manual
        profile.ipv6Address = "2001:db8::1"
        profile.ipv6PrefixLength = "64"

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setv6manual"), "IPv6 manuel doit appeler -setv6manual")
        let call = mock.calls(for: "-setv6manual").first
        XCTAssertTrue(call?.arguments.contains("2001:db8::1") ?? false, "-setv6manual doit contenir l'adresse IPv6")
        XCTAssertTrue(call?.arguments.contains("64") ?? false, "-setv6manual doit contenir le préfixe")
    }

    func test_apply_ipv6Manual_invalidAddress_throws() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.ipv6Mode = .manual
        profile.ipv6Address = "pas-une-ipv6"
        profile.ipv6PrefixLength = "64"

        await XCTAssertThrowsErrorAsync(try await applier.apply(profile)) { error in
            guard case AppError.invalidProfile = error else {
                XCTFail("Attendu AppError.invalidProfile pour adresse IPv6 invalide, reçu \(error)")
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
                XCTFail("Attendu AppError.invalidProfile pour préfixe IPv6 invalide, reçu \(error)")
                return
            }
        }
    }

    // MARK: - IP statique — masque invalide

    func test_apply_staticIP_invalidMask_throws() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testStaticIP()
        profile.subnetMask = "pas-un-masque"

        await XCTAssertThrowsErrorAsync(try await applier.apply(profile)) { error in
            guard case AppError.invalidProfile = error else {
                XCTFail("Attendu AppError.invalidProfile pour masque invalide, reçu \(error)")
                return
            }
        }
        XCTAssertFalse(mock.hasCommand("-setmanual"), "Aucune commande ne doit être envoyée si le masque est invalide")
    }

    // MARK: - Proxy manuel HTTP / HTTPS / SOCKS

    func test_apply_proxyHTTP_callsSetWebProxy() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock)

        var profile = NetworkProfile.testDHCP()
        profile.proxy.isEnabled = true
        profile.proxy.httpHost = "proxy.corp.local"
        profile.proxy.httpPort = "8080"

        try await applier.apply(profile)

        XCTAssertTrue(mock.hasCommand("-setwebproxy"), "Un proxy HTTP configuré doit appeler -setwebproxy")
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

        XCTAssertTrue(mock.hasCommand("-setsecurewebproxy"), "Un proxy HTTPS configuré doit appeler -setsecurewebproxy")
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

        XCTAssertTrue(mock.hasCommand("-setsocksfirewallproxy"), "Un proxy SOCKS configuré doit appeler -setsocksfirewallproxy")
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

        XCTAssertTrue(mock.hasCommand("-setproxybypassdomains"), "Des bypass domains doivent appeler -setproxybypassdomains")
        let call = mock.calls(for: "-setproxybypassdomains").first
        XCTAssertTrue(call?.arguments.contains("*.local") ?? false)
    }

    // MARK: - Lot unique, retour arrière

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

    // MARK: - Mode d'exécution

    func test_apply_usesQuickAccessOnlyWhenEveryCommandIsCovered() async throws {
        let mock = MockNetworkSetupExecutor()
        let applier = NetworkApplier.test(mock, quickAccess: .active(includesProxy: false))
        try await applier.apply(.testDHCP())
        XCTAssertEqual(mock.capturedCommands.last?.mode, .sudo)
        try await applier.apply(.testProxyPAC())
        XCTAssertEqual(mock.capturedCommands.last?.mode, .osascript)
        try await NetworkApplier.test(mock, quickAccess: .active(includesProxy: true)).apply(.testProxyPAC())
        XCTAssertEqual(mock.capturedCommands.last?.mode, .sudo)
        try await NetworkApplier.test(mock, quickAccess: .outdated).apply(.testDHCP())
        XCTAssertEqual(mock.capturedCommands.last?.mode, .osascript)
    }

    // MARK: - Applications simultanées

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

    /// Une fois commencée, une application va au bout : l'interrompre laisserait un état mixte.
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

        XCTAssertTrue(mock.hasCommand("-setdhcp"), "renewDHCP doit appeler -setdhcp")
    }
}

// MARK: - XCTest async helper

/// Extension pour asserter qu'une closure async lève une erreur.
func XCTAssertThrowsErrorAsync<T>(
    _ expression: @autoclosure () async throws -> T,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath,
    line: UInt = #line,
    _ errorHandler: (_ error: Error) -> Void = { _ in }
) async {
    do {
        _ = try await expression()
        XCTFail(message().isEmpty ? "Attendu une erreur, mais aucune n'a été levée" : message(), file: file, line: line)
    } catch {
        errorHandler(error)
    }
}
