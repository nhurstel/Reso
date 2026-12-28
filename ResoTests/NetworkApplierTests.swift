import XCTest
@testable import Reso

// MARK: - ShellQuoting Tests
// Vérifié par un aller-retour dans un vrai /bin/sh : c'est l'argument reçu qui compte,
// pas la forme de l'échappement.

final class ShellQuotingTests: XCTestCase {

    func testArgumentsSurviveARealShell() async throws {
        for argument in [
            "hello", "hello world", "it's", "a'b'c", "", "$HOME", "`id`", "$(id)", "a;b|c&d", "<x>", "*",
            "USB 10/100/1000 LAN (2)", "Réseau-Café", "日本語", "\"guillemets\"", "\\",
        ] {
            let output = try await ProcessRunner.run("/bin/sh", ["-c", "printf '%s' \(ShellQuoting.posix(argument))"])
            XCTAssertEqual(output.stdout, argument)
        }
    }

    func testControlCharactersAreRefused() {
        for argument in ["a\nb", "a\rb", "a\0b", "\u{1B}[0m"] {
            XCTAssertThrowsError(try ShellQuoting.validate(argument))
        }
        XCTAssertNoThrow(try ShellQuoting.validate("USB LAN (2) & Réseau"))
    }

    func testAppleScriptErrorIsReadable() {
        XCTAssertEqual(
            PrivilegedShell.cleanedMessage("0:52: execution error: Wi-Fi is not a recognized network service. (4)\n"),
            "Wi-Fi is not a recognized network service.")
    }
}

// MARK: - Validation Tests

final class ProfileValidatorTests: XCTestCase {

    func testSubnetMasks() {
        for mask in ["255.255.255.0", "255.255.255.255", "128.0.0.0", "255.255.254.0"] {
            XCTAssertTrue(IPValidator.isValidSubnetMask(mask), mask)
        }
        for mask in ["0.0.0.0", "255.0.255.0", "192.168.1.1", "0.255.255.255", "24", ""] {
            XCTAssertFalse(IPValidator.isValidSubnetMask(mask), mask)
        }
    }

    func testStrictIPv4() {
        for ip in ["+1.2.3.4", "1.2.3.4 ", "1.2.3", "1.2.3.4.5"] {
            XCTAssertFalse(IPValidator.isValidIPv4(ip), ip)
        }
    }

    // MARK: - validateProxySettings — pacURL

    func testValidatePACURLAcceptsHTTP() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.pacURL = "http://pac.example.com/proxy.pac"
        XCTAssertEqual(ProfileValidator.problems(in: proxy), [])
    }

    func testValidatePACURLAcceptsHTTPS() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.pacURL = "https://pac.corp.local/proxy.pac"
        XCTAssertEqual(ProfileValidator.problems(in: proxy), [])
    }

    func testValidatePACURLRejectsFileScheme() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.pacURL = "file:///etc/proxy.pac"
        XCTAssertEqual(ProfileValidator.problems(in: proxy).count, 1)
    }

    func testValidatePACURLRejectsJavascriptScheme() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.pacURL = "javascript:alert(1)"
        XCTAssertEqual(ProfileValidator.problems(in: proxy).count, 1)
    }

    func testValidatePACURLRejectsFTPScheme() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.pacURL = "ftp://proxy.example.com/file.pac"
        XCTAssertEqual(ProfileValidator.problems(in: proxy).count, 1)
    }

    func testValidatePACURLRejectsMalformedURL() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.pacURL = "not a url"
        XCTAssertEqual(ProfileValidator.problems(in: proxy).count, 1)
    }

    func testValidatePACURLEmptyIsSkipped() {
        // Empty pacURL means hasPAC == false → no validation, no throw
        let proxy = ProxyConfig(isEnabled: true)
        XCTAssertEqual(ProfileValidator.problems(in: proxy), [])
    }

    // MARK: - validateSearchDomains

    func testValidateSearchDomainsAcceptsValidDomains() {
        XCTAssertTrue(["example.com", "corp.local", "192.168.1.0"].allSatisfy(ProfileValidator.isValidDomain))
    }

    func testValidateSearchDomainsAcceptsSingleLabel() {
        XCTAssertTrue(["localhost", "internal"].allSatisfy(ProfileValidator.isValidDomain))
    }

    func testValidateSearchDomainsRejectsPathTraversal() {
        XCTAssertFalse(ProfileValidator.isValidDomain("../etc"))
    }

    func testValidateSearchDomainsRejectsShellInjection() {
        XCTAssertFalse(ProfileValidator.isValidDomain(";rm -rf"))
    }

    func testValidateSearchDomainsRejectsWildcard() {
        XCTAssertFalse(ProfileValidator.isValidDomain("*"))
    }

    func testValidateSearchDomainsRejectsEmpty() {
        XCTAssertFalse(ProfileValidator.isValidDomain(""))
    }

    func testValidateSearchDomainsRejectsDomainWithSpaces() {
        XCTAssertFalse(ProfileValidator.isValidDomain("my domain.com"))
    }

    // MARK: - validateProxySettings — bypassDomains

    func testValidateBypassDomainsAcceptsWildcardDomain() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.bypassDomains = "*.example.com"
        XCTAssertEqual(ProfileValidator.problems(in: proxy), [])
    }

    func testValidateBypassDomainsAcceptsCIDR() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.bypassDomains = "192.168.0.0/16"
        XCTAssertEqual(ProfileValidator.problems(in: proxy), [])
    }

    func testValidateBypassDomainsAcceptsLocalhost() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.bypassDomains = "localhost"
        XCTAssertEqual(ProfileValidator.problems(in: proxy), [])
    }

    func testValidateBypassDomainsAcceptsMultipleValidEntries() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.bypassDomains = "*.local, 192.168.0.0/16, localhost"
        XCTAssertEqual(ProfileValidator.problems(in: proxy), [])
    }

    func testValidateBypassDomainsRejectsDoubleWildcard() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.bypassDomains = "**"
        XCTAssertEqual(ProfileValidator.problems(in: proxy).count, 1)
    }

    func testValidateBypassDomainsRejectsNestedWildcard() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.bypassDomains = "*.*.example.com"
        XCTAssertEqual(ProfileValidator.problems(in: proxy).count, 1)
    }

    func testValidateBypassDomainsRejectsShellInjection() {
        var proxy = ProxyConfig(isEnabled: true)
        proxy.bypassDomains = ";cmd"
        XCTAssertEqual(ProfileValidator.problems(in: proxy).count, 1)
    }

    func testValidateBypassDomainsEmptyIsSkipped() {
        // Empty bypassDomains means hasBypass == false → no validation, no throw
        let proxy = ProxyConfig(isEnabled: true)
        XCTAssertEqual(ProfileValidator.problems(in: proxy), [])
    }
}
