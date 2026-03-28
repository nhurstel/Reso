import XCTest
import SystemConfiguration
@testable import Reso

// MARK: - Network reachability helper (tests only)

private enum NetworkReachability {
    /// Vérifie si une connexion internet est disponible (best-effort, sans garantie DNS).
    static var isConnected: Bool {
        guard let reachability = SCNetworkReachabilityCreateWithName(nil, "8.8.8.8") else {
            return false
        }
        var flags = SCNetworkReachabilityFlags()
        guard SCNetworkReachabilityGetFlags(reachability, &flags) else { return false }
        let isReachable = flags.contains(.reachable)
        let needsConnection = flags.contains(.connectionRequired)
        return isReachable && !needsConnection
    }
}

final class DiagnosticTests: XCTestCase {

    // MARK: - DiagnosticService (appels réseau — ignorés si pas de connexion)

    func testExternalIPFetch() async throws {
        try XCTSkipUnless(NetworkReachability.isConnected, "Requires network")
        let ip = await DiagnosticService.fetchExternalIP()
        // Doit retourner quelque chose (IP ou message d'erreur)
        XCTAssertFalse(ip.isEmpty, "L'IP externe ne devrait pas être vide")
        // Si on a une IP valide (pas un message d'erreur)
        if !ip.hasPrefix("Erreur") {
            XCTAssertTrue(ip.isValidIPv4 || ip.isValidIPv6, "Résultat inattendu : \(ip)")
        }
    }

    func testDNSLookup() async throws {
        try XCTSkipUnless(NetworkReachability.isConnected, "Requires network")
        let result = await DiagnosticService.dnsLookup(host: "apple.com", recordType: "A")
        XCTAssertFalse(result.isEmpty, "Le résultat DNS ne devrait pas être vide")
        XCTAssertNotEqual(result, "Aucun résultat", "apple.com devrait avoir des enregistrements A")
    }

    func testDNSLookupInvalidHost() async throws {
        try XCTSkipUnless(NetworkReachability.isConnected, "Requires network")
        let result = await DiagnosticService.dnsLookup(host: "thishostdoesnotexist12345.invalid", recordType: "A")
        // Ne doit pas crasher, doit retourner quelque chose
        XCTAssertFalse(result.isEmpty)
    }

    func testDNSLookupMX() async throws {
        try XCTSkipUnless(NetworkReachability.isConnected, "Requires network")
        let result = await DiagnosticService.dnsLookup(host: "google.com", recordType: "MX")
        XCTAssertFalse(result.isEmpty)
        // google.com a des enregistrements MX
        if !result.hasPrefix("Erreur") {
            XCTAssertNotEqual(result, "Aucun résultat")
        }
    }

    // MARK: - Input Validation

    func testIsValidHost() {
        XCTAssertTrue(DiagnosticService.isValidHost("8.8.8.8"))
        XCTAssertTrue(DiagnosticService.isValidHost("google.com"))
        XCTAssertTrue(DiagnosticService.isValidHost("my-host.local"))

        // Métacaractères shell interdits
        XCTAssertFalse(DiagnosticService.isValidHost(""))
        XCTAssertFalse(DiagnosticService.isValidHost("host;rm -rf"))
        XCTAssertFalse(DiagnosticService.isValidHost("host|cat /etc/passwd"))
        XCTAssertFalse(DiagnosticService.isValidHost("host&echo bad"))
        XCTAssertFalse(DiagnosticService.isValidHost("$(whoami)"))
        XCTAssertFalse(DiagnosticService.isValidHost("`id`"))
    }

    // MARK: - DiagnosticViewModel

    @MainActor
    func testDiagnosticViewModelDefaults() {
        let vm = DiagnosticViewModel()
        XCTAssertEqual(vm.selectedTab, .ping)
        XCTAssertEqual(vm.pingHost, "8.8.8.8")
        XCTAssertEqual(vm.pingCount, 10)
        XCTAssertFalse(vm.isPinging)
        XCTAssertTrue(vm.pingOutput.isEmpty)
        XCTAssertEqual(vm.dnsRecordType, "A")
        XCTAssertTrue(vm.dnsHost.isEmpty)
        XCTAssertFalse(vm.isLookingUp)
        XCTAssertTrue(vm.externalIP.isEmpty)
        XCTAssertFalse(vm.isFetchingIP)
    }

    @MainActor
    func testDiagnosticViewModelRecordTypes() {
        XCTAssertEqual(DiagnosticViewModel.recordTypes.count, 8)
        XCTAssertTrue(DiagnosticViewModel.recordTypes.contains("A"))
        XCTAssertTrue(DiagnosticViewModel.recordTypes.contains("AAAA"))
        XCTAssertTrue(DiagnosticViewModel.recordTypes.contains("MX"))
        XCTAssertTrue(DiagnosticViewModel.recordTypes.contains("NS"))
        XCTAssertTrue(DiagnosticViewModel.recordTypes.contains("CNAME"))
        XCTAssertTrue(DiagnosticViewModel.recordTypes.contains("TXT"))
    }
}
