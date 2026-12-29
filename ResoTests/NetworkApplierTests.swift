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

    /// Un accent combinant se colle au caractère précédent : Swift voit alors un autre
    /// caractère que `'`, mais le shell et AppleScript y voient toujours un délimiteur.
    private let disguisedDelimiters = [
        "'\u{301}", "'\u{301};echo INJECTE;'\u{301}", "\"\u{301}", "\"\u{301} & \"x", "\\\u{301}", "\\\u{301}\"",
    ]

    func testDisguisedDelimitersSurviveARealShell() async throws {
        for argument in disguisedDelimiters {
            let output = try await ProcessRunner.run("/bin/sh", ["-c", "printf '%s' \(ShellQuoting.posix(argument))"])
            XCTAssertEqual(Array(output.stdout.utf8), Array(argument.utf8), argument)
        }
    }

    func testDisguisedDelimitersSurviveARealAppleScript() async throws {
        for argument in disguisedDelimiters {
            let output = try await ProcessRunner.run(
                "/usr/bin/osascript", ["-e", "return \"\(ShellQuoting.appleScript(argument))\""])
            XCTAssertEqual(Array(output.stdout.utf8), Array("\(argument)\n".utf8), argument)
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

    func testPACURLAcceptsOnlyPlainAddresses() {
        for url in ["http://proxy.example.com/proxy.pac", "https://192.0.2.1:8080/p.pac?site=a&x=1"] {
            XCTAssertTrue(ProfileValidator.isValidPACURL(url), url)
        }
        for url in ["http://x.test/'", "http://x.test/'\u{301}", "http://x.test/\"", "http://x.test/a b", "http://x.test/\\",
                    "http://x.test/é", "ftp://x.test/p.pac", "file:///etc/hosts"] {
            XCTAssertFalse(ProfileValidator.isValidPACURL(url), url)
        }
    }

    func testPACSecretsStayOutOfMessagesAndLogs() {
        var proxy = ProxyConfig()
        proxy.isEnabled = true
        proxy.pacURL = "ftp://alice:secret@x.test/p.pac?token=abc"
        let messages = ProfileValidator.problems(in: proxy)
        XCTAssertEqual(messages.count, 1)
        XCTAssertFalse(messages.joined().contains("secret"))

        let logged = PrivilegedCommand.networksetup(
            "-setautoproxyurl", ["Wi-Fi", "https://alice:secret@x.test/p.pac?token=abc"]).logDescription
        XCTAssertEqual(logged, "-setautoproxyurl Wi-Fi https://x.test/p.pac")
        XCTAssertEqual(
            PrivilegedCommand.networksetup("-setdnsservers", ["Wi-Fi", "1.1.1.1"]).logDescription,
            "-setdnsservers Wi-Fi 1.1.1.1")
    }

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
