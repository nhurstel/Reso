import XCTest
@testable import Reso

// MARK: - Formats

final class MeasureTests: XCTestCase {

    /// 14:02:07 in the time zone of the Mac that runs the test.
    private func localDate() throws -> Date {
        try XCTUnwrap(Calendar.current.date(from: DateComponents(
            year: 2026, month: 12, day: 29, hour: 14, minute: 2, second: 7)))
    }

    func testDatesInText() throws {
        let date = try localDate()
        XCTAssertEqual(Measure.time(date), "2:02\u{202F}PM")
        XCTAssertEqual(Measure.day(date), "December 29, 2026")
        XCTAssertEqual(Measure.dayAndTime(date), "December 29, 2026 at 2:02\u{202F}PM")
    }

    func testDatesInTables() throws {
        let date = try localDate()
        XCTAssertEqual(Measure.tableTime(date), "2:02:07\u{202F}PM")
        XCTAssertEqual(Measure.tableDate(date), "12/29/2026, 2:02\u{202F}PM")
    }

    func testFrenchDates() throws {
        let (date, french) = (try localDate(), Locale(identifier: "fr_FR"))
        XCTAssertEqual(Measure.time(date, locale: french), "14\u{A0}h\u{A0}02")
        XCTAssertEqual(Measure.day(date, locale: french), "29\u{A0}décembre\u{A0}2026")
        XCTAssertEqual(Measure.dayAndTime(date, locale: french), "29\u{A0}décembre\u{A0}2026, 14\u{A0}h\u{A0}02")
        XCTAssertEqual(Measure.tableTime(date, locale: french), "14:02:07")
        XCTAssertEqual(Measure.tableDate(date, locale: french), "29/12/2026 14:02")
        let firstOfMonth = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1)))
        XCTAssertEqual(Measure.day(firstOfMonth, locale: french), "1er\u{A0}janvier\u{A0}2027")
    }

    func testPercent() {
        XCTAssertEqual(Measure.percent(0.5, locale: Locale(identifier: "en_US")), "0.5%")
        XCTAssertEqual(Measure.percent(0.5, locale: Locale(identifier: "fr_FR")), "0,5\u{A0}%")
    }

    /// On a German Mac, Reso is in English: German number formats, but English month names.
    func testLanguageOfTheAppWithTheRegionOfTheMac() throws {
        let german = Measure.locale(language: "en", system: Locale(identifier: "de_DE"))
        XCTAssertEqual(german.identifier, "en_DE")
        XCTAssertTrue(Measure.day(try localDate(), locale: german).contains("December"))
        XCTAssertEqual(Measure.locale(language: "fr", system: Locale(identifier: "fr_CA")).identifier, "fr_CA")
    }

    /// A log read on another computer must keep the exact time.
    func testFileTimestampKeepsTheInstant() throws {
        let date = try localDate()
        XCTAssertTrue(Measure.fileTimestamp(date).hasPrefix("2026-12-29T14:02:07"))
        XCTAssertEqual(ISO8601DateFormatter().date(from: Measure.fileTimestamp(date)), date)
    }

    func testDuration() {
        XCTAssertEqual(Measure.duration(0), "0\u{A0}s")
        XCTAssertEqual(Measure.duration(59), "59\u{A0}s")
        XCTAssertEqual(Measure.duration(307), "5\u{A0}min\u{A0}07\u{A0}s")
        XCTAssertEqual(Measure.duration(7_500), "2\u{A0}h\u{A0}05\u{A0}min")
    }

    @MainActor
    func testFileNames() throws {
        let date = try localDate()
        var profile = NetworkProfile(
            name: "Lighting — Stage 2", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        XCTAssertEqual(
            ProfileImportExport.fileName(for: [profile, profile], date: date), "2026-12-29-reso-profiles.resoprofile")
        XCTAssertEqual(
            ProfileImportExport.fileName(for: [profile], date: date), "reso-lighting-stage-2.resoprofile")
        profile.name = "/"
        XCTAssertEqual(
            ProfileImportExport.fileName(for: [profile], date: date), "2026-12-29-reso-profiles.resoprofile")
        XCTAssertEqual(BugReporter.fileName(date: date), "2026-12-29-reso-rapport.log")
    }
}

// MARK: - Action in progress

@MainActor
final class BusyActionTests: XCTestCase {

    private func makeViewModel(history: HistoryStore) -> ProfileViewModel {
        ProfileViewModel(
            profileStore: ProfileStore(storage: .ephemeral()), historyStore: history,
            applier: .test(MockNetworkSetupExecutor()), networkService: .simulated { [] })
    }

    private let profile = NetworkProfile(name: "Office", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")

    func testButtonIgnoresPressesWhileBusy() {
        var count = 0
        ActionButton("Apply Profile", isBusy: true) { count += 1 }.press()
        XCTAssertEqual(count, 0)
        ActionButton("Apply Profile", isBusy: false) { count += 1 }.press()
        XCTAssertEqual(count, 1)
    }

    /// A second press while applying does not apply a second time.
    func testOperationNamesTheBusyButtonAndEnds() async {
        let history = HistoryStore(storage: .ephemeral())
        let vm = makeViewModel(history: history)
        vm.saveProfile(profile)

        vm.applyProfile(profile)
        XCTAssertEqual(vm.operation, .apply(profile.id))
        vm.applyProfile(profile)
        for _ in 0..<300 where vm.isApplying { try? await Task.sleep(for: .milliseconds(10)) }

        XCTAssertNil(vm.operation)
        XCTAssertEqual(history.snapshots.count, 1)
    }

    func testSuccessMessageGivesTheTime() {
        let vm = makeViewModel(history: HistoryStore(storage: .ephemeral()))
        vm.saveProfile(profile)
        let message = vm.applySuccess ?? "no message"
        XCTAssertNotNil(
            message.range(of: "at \\d{1,2}:\\d{2}\u{202F}[AP]M$", options: .regularExpression), message)
    }
}

// MARK: - Connection lost

/// Flag read by the probe off the main thread.
private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Bool
    init(_ value: Bool) { stored = value }
    var value: Bool {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

@MainActor
final class ConnectionLossTests: XCTestCase {

    /// Three missed readings signal the loss. A received reading cancels it.
    func testLossIsReportedAfterThreeMissesThenCleared() async {
        let isLinkUp = LockedFlag(true)
        let probe = MonitoringProbe(
            counters: { _ in isLinkUp.value ? InterfaceCounters(bytesIn: 0, bytesOut: 0) : nil },
            latency: { _ in isLinkUp.value ? 4 : nil },
            dnsTime: { isLinkUp.value ? 9 : nil })
        let service = MonitoringService(probe: probe, interval: .milliseconds(20))
        service.start(interface: "en0", gateway: "192.168.1.1")
        defer { service.stop() }

        await waitUntil { service.samples.contains(where: \.isReceived) }
        XCTAssertNil(service.lostSince)

        isLinkUp.value = false
        await waitUntil { service.lostSince != nil }
        let last = service.samples.last(where: \.isReceived)?.timestamp
        XCTAssertEqual(service.lostSince, last)

        isLinkUp.value = true
        await waitUntil { service.lostSince == nil }
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), "condition never met")
    }
}
