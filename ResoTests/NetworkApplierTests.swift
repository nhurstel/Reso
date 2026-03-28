import XCTest
@testable import Reso

// MARK: - NetworkApplier Tests

final class NetworkApplierTests: XCTestCase {

    // MARK: - escapeForShell

    @MainActor
    func testEscapeSimpleString() {
        let applier = NetworkApplier()
        XCTAssertEqual(applier.escapeForShell("hello"), "'hello'")
    }

    @MainActor
    func testEscapeStringWithSpaces() {
        let applier = NetworkApplier()
        XCTAssertEqual(applier.escapeForShell("hello world"), "'hello world'")
    }

    @MainActor
    func testEscapeStringWithSingleQuote() {
        let applier = NetworkApplier()
        XCTAssertEqual(applier.escapeForShell("it's"), "'it'\\''s'")
    }

    @MainActor
    func testEscapeEmptyString() {
        let applier = NetworkApplier()
        XCTAssertEqual(applier.escapeForShell(""), "''")
    }

    @MainActor
    func testEscapeStringWithSpecialChars() {
        let applier = NetworkApplier()
        // Special chars inside single quotes are literal — they should pass through
        XCTAssertEqual(applier.escapeForShell("$HOME"), "'$HOME'")
        XCTAssertEqual(applier.escapeForShell("a;b"), "'a;b'")
    }

    @MainActor
    func testEscapeStringWithMultipleSingleQuotes() {
        let applier = NetworkApplier()
        XCTAssertEqual(applier.escapeForShell("a'b'c"), "'a'\\''b'\\''c'")
    }

    // MARK: - validateArgument

    @MainActor
    func testValidateCleanArgument() {
        let applier = NetworkApplier()
        XCTAssertNoThrow(try applier.validateArgument("192.168.1.1"))
        XCTAssertNoThrow(try applier.validateArgument("Wi-Fi"))
        XCTAssertNoThrow(try applier.validateArgument("en0"))
        XCTAssertNoThrow(try applier.validateArgument("255.255.255.0"))
    }

    @MainActor
    func testValidateArgumentRejectsSemicolon() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateArgument("a;b"))
    }

    @MainActor
    func testValidateArgumentRejectsPipe() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateArgument("a|b"))
    }

    @MainActor
    func testValidateArgumentRejectsAmpersand() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateArgument("a&b"))
    }

    @MainActor
    func testValidateArgumentRejectsBacktick() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateArgument("`cmd`"))
    }

    @MainActor
    func testValidateArgumentRejectsDollar() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateArgument("$HOME"))
    }

    @MainActor
    func testValidateArgumentRejectsParentheses() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateArgument("$(cmd)"))
    }

    @MainActor
    func testValidateArgumentRejectsNewline() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateArgument("a\nb"))
        XCTAssertThrowsError(try applier.validateArgument("a\rb"))
    }

    @MainActor
    func testValidateArgumentRejectsAngleBrackets() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateArgument("a>b"))
        XCTAssertThrowsError(try applier.validateArgument("a<b"))
    }

    @MainActor
    func testValidateArgumentAcceptsUnicode() {
        let applier = NetworkApplier()
        XCTAssertNoThrow(try applier.validateArgument("Réseau-Café"))
        XCTAssertNoThrow(try applier.validateArgument("日本語ネットワーク"))
    }

    // MARK: - forbiddenChars coverage

    @MainActor
    func testAllForbiddenCharsRejected() {
        let applier = NetworkApplier()
        for char in NetworkApplier.forbiddenChars {
            XCTAssertThrowsError(
                try applier.validateArgument("test\(char)arg"),
                "Should reject character: \(char)"
            )
        }
    }

    // MARK: - resolveNetworkServiceName

    func testResolveNetworkServiceNameForUnknownBSD() {
        // Unknown interface should return nil
        let name = NetworkApplier.resolveNetworkServiceName(forBSD: "zz999")
        XCTAssertNil(name, "Une interface BSD inconnue doit retourner nil")
    }

    // MARK: - validateProxySettings — pacURL

    @MainActor
    func testValidatePACURLAcceptsHTTP() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.pacURL = "http://pac.example.com/proxy.pac"
        XCTAssertNoThrow(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidatePACURLAcceptsHTTPS() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.pacURL = "https://pac.corp.local/proxy.pac"
        XCTAssertNoThrow(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidatePACURLRejectsFileScheme() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.pacURL = "file:///etc/proxy.pac"
        XCTAssertThrowsError(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidatePACURLRejectsJavascriptScheme() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.pacURL = "javascript:alert(1)"
        XCTAssertThrowsError(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidatePACURLRejectsFTPScheme() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.pacURL = "ftp://proxy.example.com/file.pac"
        XCTAssertThrowsError(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidatePACURLRejectsMalformedURL() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.pacURL = "not a url"
        XCTAssertThrowsError(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidatePACURLEmptyIsSkipped() {
        // Empty pacURL means hasPAC == false → no validation, no throw
        let applier = NetworkApplier()
        let proxy = ProxyConfig()
        XCTAssertNoThrow(try applier.validateProxySettings(proxy))
    }

    // MARK: - validateSearchDomains

    @MainActor
    func testValidateSearchDomainsAcceptsValidDomains() {
        let applier = NetworkApplier()
        XCTAssertNoThrow(try applier.validateSearchDomains(["example.com", "corp.local", "192.168.1.0"]))
    }

    @MainActor
    func testValidateSearchDomainsAcceptsSingleLabel() {
        let applier = NetworkApplier()
        XCTAssertNoThrow(try applier.validateSearchDomains(["localhost", "internal"]))
    }

    @MainActor
    func testValidateSearchDomainsRejectsPathTraversal() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateSearchDomains(["../etc"]))
    }

    @MainActor
    func testValidateSearchDomainsRejectsShellInjection() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateSearchDomains([";rm -rf"]))
    }

    @MainActor
    func testValidateSearchDomainsRejectsWildcard() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateSearchDomains(["*"]))
    }

    @MainActor
    func testValidateSearchDomainsRejectsEmpty() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateSearchDomains([""]))
    }

    @MainActor
    func testValidateSearchDomainsRejectsDomainWithSpaces() {
        let applier = NetworkApplier()
        XCTAssertThrowsError(try applier.validateSearchDomains(["my domain.com"]))
    }

    @MainActor
    func testValidateSearchDomainsAcceptsEmpty() {
        // Empty array → no iteration, no throw
        let applier = NetworkApplier()
        XCTAssertNoThrow(try applier.validateSearchDomains([]))
    }

    // MARK: - validateProxySettings — bypassDomains

    @MainActor
    func testValidateBypassDomainsAcceptsWildcardDomain() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.bypassDomains = "*.example.com"
        XCTAssertNoThrow(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidateBypassDomainsAcceptsCIDR() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.bypassDomains = "192.168.0.0/16"
        XCTAssertNoThrow(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidateBypassDomainsAcceptsLocalhost() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.bypassDomains = "localhost"
        XCTAssertNoThrow(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidateBypassDomainsAcceptsMultipleValidEntries() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.bypassDomains = "*.local, 192.168.0.0/16, localhost"
        XCTAssertNoThrow(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidateBypassDomainsRejectsDoubleWildcard() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.bypassDomains = "**"
        XCTAssertThrowsError(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidateBypassDomainsRejectsNestedWildcard() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.bypassDomains = "*.*.example.com"
        XCTAssertThrowsError(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidateBypassDomainsRejectsShellInjection() {
        let applier = NetworkApplier()
        var proxy = ProxyConfig()
        proxy.bypassDomains = ";cmd"
        XCTAssertThrowsError(try applier.validateProxySettings(proxy))
    }

    @MainActor
    func testValidateBypassDomainsEmptyIsSkipped() {
        // Empty bypassDomains means hasBypass == false → no validation, no throw
        let applier = NetworkApplier()
        let proxy = ProxyConfig()
        XCTAssertNoThrow(try applier.validateProxySettings(proxy))
    }
}
