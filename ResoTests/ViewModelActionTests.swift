import XCTest
@testable import Reso

// MARK: - Actions of the profile screen

@MainActor
final class ProfileViewModelActionTests: XCTestCase {

    private let executor = MockNetworkSetupExecutor()
    private let store = ProfileStore(storage: .ephemeral())
    private let history = HistoryStore(storage: .ephemeral())
    private lazy var vm = ProfileViewModel(
        profileStore: store, historyStore: history, applier: .test(executor),
        networkService: .simulated { [.mockWifi] })

    private func add(_ names: String...) -> [NetworkProfile] {
        names.map { name in
            let profile = NetworkProfile(name: name, interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
            store.add(profile)
            return profile
        }
    }

    private func finishOperation() async {
        for _ in 0..<300 where vm.isApplying { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(vm.operation)
    }

    // MARK: Profiles

    func testEditedProfileReplacesTheOriginal() throws {
        var profile = add("Office")[0]
        vm.editProfile(profile)
        XCTAssertTrue(vm.showProfileForm)
        XCTAssertEqual(vm.profileToEdit?.id, profile.id)

        profile.name = "Head office"
        vm.saveProfile(profile)
        XCTAssertFalse(vm.showProfileForm)
        XCTAssertEqual(store.profiles.map(\.name), ["Head office"])
        XCTAssertEqual(vm.selectedProfile?.name, "Head office")
    }

    func testDuplicateIsASeparateProfile() {
        let original = add("Office")[0]
        vm.duplicateProfile(original)
        XCTAssertEqual(store.profiles.count, 2)
        XCTAssertEqual(Set(store.profiles.map(\.id)).count, 2)
    }

    func testDeletingTheSelectionOnlyDeletesTheSelection() {
        let profiles = add("A", "B", "C")
        vm.toggleProfileSelection(profiles[0], extend: false)
        vm.toggleProfileSelection(profiles[2], extend: true)
        vm.deleteSelectedProfiles()
        XCTAssertEqual(store.profiles.map(\.name), ["B"])
        XCTAssertNil(vm.selectedProfile)
        XCTAssertEqual(vm.selectedProfiles, [])
    }

    func testRemovingTheShownProfileFromTheSelectionShowsAnother() {
        let profiles = add("A", "B")
        vm.toggleProfileSelection(profiles[0], extend: false)
        vm.toggleProfileSelection(profiles[1], extend: true)
        vm.toggleProfileSelection(profiles[1], extend: true)
        XCTAssertEqual(vm.selectedProfile?.name, "A")
        XCTAssertEqual(vm.selectedProfiles, [profiles[0].id])
    }

    // MARK: Network

    func testRenewingTheLeaseSaysWhatHappened() async {
        var wifi = NetworkInterface.mockWifi
        wifi.ipv4Method = .dhcp
        vm.renewDHCP(interface: wifi)
        XCTAssertEqual(vm.operation, .renewDHCP(interface: "en0"))
        await finishOperation()
        XCTAssertTrue(executor.hasCommand("-setdhcp"))
        XCTAssertTrue(vm.applySuccess?.hasPrefix("DHCP lease of “Wi-Fi” renewed") == true, vm.applySuccess ?? "nil")

        wifi.ipv4Method = .manual
        vm.renewDHCP(interface: wifi)
        await finishOperation()
        XCTAssertTrue(vm.applySuccess?.hasPrefix("“Wi-Fi” switched to DHCP") == true, vm.applySuccess ?? "nil")
    }

    func testFlushingTheDNSCacheRunsTheTwoCommands() async {
        vm.flushDNS()
        await finishOperation()
        XCTAssertEqual(executor.capturedCommands.map(\.command), PrivilegedCommand.flushDNS.map(\.subcommand))
        XCTAssertTrue(vm.applySuccess?.hasPrefix("DNS cache flushed") == true, vm.applySuccess ?? "nil")
    }

    /// The user must learn that the interface is in a mixed state.
    func testIncompleteRollbackReachesTheScreenAndTheHistory() async {
        executor.shouldThrow = AppError.incompleteRollback(cause: "refused")
        vm.applyProfile(add("Office")[0])
        await finishOperation()
        XCTAssertTrue(vm.applyError?.hasPrefix("Previous settings partly restored.") == true, vm.applyError ?? "nil")
        XCTAssertNil(vm.applySuccess)
        XCTAssertEqual(history.snapshots.map(\.success), [false])
    }

    func testSavingWithoutAnActiveInterfaceExplainsWhy() {
        vm.saveAsProfile(nil)
        XCTAssertEqual(store.profiles.count, 0)
        XCTAssertTrue(vm.applyError?.contains("no active interface") == true, vm.applyError ?? "nil")
    }
}

// MARK: - Errors under the fields of the form

@MainActor
final class ProfileFormErrorTests: XCTestCase {

    private func form(_ change: (ProfileFormViewModel) -> Void) -> ProfileFormViewModel {
        let form = ProfileFormViewModel()
        form.ipMode = .staticIP
        form.ipv6Mode = .manual
        form.proxyEnabled = true
        form.proxyHTTPSReusesHTTP = false
        change(form)
        return form
    }

    private func errors(_ form: ProfileFormViewModel) -> [String?] {
        [form.ipError, form.maskError, form.gatewayError, form.dnsError(at: 0), form.ipv6Error, form.ipv6PrefixError,
         form.ipv6GatewayError, form.proxyHTTPPortError, form.proxyHTTPSPortError, form.proxySOCKSPortError]
    }

    private func fill(_ form: ProfileFormViewModel, _ text: String) {
        form.ipAddress = text; form.subnetMask = text; form.gateway = text; form.dns1 = text
        form.ipv6Address = text; form.ipv6PrefixLength = text; form.ipv6Gateway = text
        form.proxyHTTPPort = text; form.proxyHTTPSPort = text; form.proxySOCKSPort = text
    }

    func testEachInvalidFieldIsReported() {
        XCTAssertEqual(errors(form { fill($0, "wrong") }).filter { $0 == nil }.count, 0)
    }

    /// An empty field is not "wrong": nothing was typed yet.
    func testEmptyFieldsAreNotReported() {
        XCTAssertEqual(errors(form { fill($0, "") }).compactMap { $0 }, [])
    }

    /// What a mode does not use must not block saving.
    func testFieldsWithoutEffectAreNotReported() {
        let form = form { fill($0, "wrong"); $0.dns1 = "" }
        form.ipMode = .dhcp
        form.ipv6Mode = .automatic
        form.proxyEnabled = false
        XCTAssertEqual(errors(form).compactMap { $0 }, [])
        form.name = "Office"
        form.selectedInterfaceName = "en0"
        XCTAssertEqual(form.problems, [])
    }

    func testPresetAndPrefixFillTheFields() throws {
        let form = ProfileFormViewModel()
        form.applyDNSPreset(try XCTUnwrap(DNSPreset.all.first { $0.name == "Quad9" }))
        XCTAssertEqual(form.dnsServers, ["9.9.9.9", "149.112.112.112"])
        for (prefix, mask) in [(8, "255.0.0.0"), (23, "255.255.254.0"), (30, "255.255.255.252"), (32, "255.255.255.255")] {
            form.applyMaskFromCIDR(prefix)
            XCTAssertEqual(form.subnetMask, mask)
        }
    }
}

// MARK: - Console and bug report

@MainActor
final class DebugConsoleTests: XCTestCase {

    func testFiltersCombine() {
        let console = DebugConsoleService()
        console.log("one", category: "network", level: .error)
        console.log("two", category: "network", level: .info)
        console.log("three", category: "apply", level: .error)
        XCTAssertEqual(console.availableCategories, ["apply", "network"])
        console.filterCategory = "network"
        XCTAssertEqual(console.filteredEntries.map(\.message), ["one", "two"])
        console.filterLevel = .error
        XCTAssertEqual(console.filteredEntries.map(\.message), ["one"])
        console.clear()
        XCTAssertEqual(console.filteredEntries.count, 0)
    }

    /// Reso can stay open for weeks: the oldest messages make room for the others.
    func testOldestMessagesAreDropped() {
        let console = DebugConsoleService()
        for index in 0..<(console.maxEntries + 3) { console.log("\(index)", category: "network") }
        XCTAssertEqual(console.entries.count, console.maxEntries)
        XCTAssertEqual(console.entries.first?.message, "3")
    }

    func testReportKeepsTheLatestMessages() {
        let console = DebugConsoleService()
        for index in 0..<(BugReporter.maxEntries + 10) { console.log("message \(index).", category: "network", level: .warning) }
        let lines = BugReporter.generateReport(logs: console.entries).components(separatedBy: "\n")
        XCTAssertEqual(lines.first, "Reso bug report")
        XCTAssertTrue(lines.contains("Messages: 150 of 160"))
        XCTAssertEqual(lines.filter { $0.contains("[network]") }.count, 150)
        XCTAssertTrue(lines.last?.hasSuffix("Warning [network] message 159.") == true, lines.last ?? "nil")
        XCTAssertFalse(lines.contains { $0.hasSuffix(" message 9.") })
    }
}

// MARK: - Host typed in a proxy field

final class HostValidationTests: XCTestCase {

    /// The value ends up in a command: options and shell characters are refused.
    func testRejectsOptionsAndShellCharacters() {
        for host in ["", "-f", "--help", "@8.8.8.8", "+trace", "a b", "host/8", "host;rm -rf", "$(whoami)", "`id`", "a|b"] {
            XCTAssertFalse(ProfileValidator.isValidHost(host), host)
        }
        for host in ["proxy.example.com", "my-host.local", "10.0.0.1", "2001:db8::1"] {
            XCTAssertTrue(ProfileValidator.isValidHost(host), host)
        }
    }
}
