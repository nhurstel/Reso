import XCTest
@testable import Reso

// MARK: - Formats de la charte

final class MeasureTests: XCTestCase {

    /// 14 h 02 min 07 s à l'heure du Mac qui lance le test.
    private func localDate() throws -> Date {
        try XCTUnwrap(Calendar.current.date(from: DateComponents(
            year: 2026, month: 12, day: 29, hour: 14, minute: 2, second: 7)))
    }

    func testDatesInText() throws {
        let date = try localDate()
        XCTAssertEqual(Measure.time(date), "14\u{A0}h\u{A0}02")
        XCTAssertEqual(Measure.day(date), "29\u{A0}décembre\u{A0}2026")
        XCTAssertEqual(Measure.dayAndTime(date), "29\u{A0}décembre\u{A0}2026, 14\u{A0}h\u{A0}02")
    }

    func testDatesInTables() throws {
        let date = try localDate()
        XCTAssertEqual(Measure.tableTime(date), "14:02:07")
        XCTAssertEqual(Measure.tableDate(date), "29/12/2026\u{A0}14:02")
    }

    /// Un journal lu sur un autre poste doit garder l'instant exact.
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
            name: "Éclairage — Régie 2", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        XCTAssertEqual(
            ProfileImportExport.fileName(for: [profile, profile], date: date), "2026-12-29-reso-profils.resoprofile")
        XCTAssertEqual(
            ProfileImportExport.fileName(for: [profile], date: date), "reso-eclairage-regie-2.resoprofile")
        profile.name = "/"
        XCTAssertEqual(
            ProfileImportExport.fileName(for: [profile], date: date), "2026-12-29-reso-profils.resoprofile")
        XCTAssertEqual(BugReporter.fileName(date: date), "2026-12-29-reso-rapport.log")
    }
}

// MARK: - Action en cours

@MainActor
final class BusyActionTests: XCTestCase {

    private func makeViewModel(history: HistoryStore) -> ProfileViewModel {
        ProfileViewModel(
            profileStore: ProfileStore(storage: .ephemeral()), historyStore: history,
            applier: .test(MockNetworkSetupExecutor()), networkService: .simulated { [] })
    }

    private let profile = NetworkProfile(name: "Bureau", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")

    func testButtonIgnoresPressesWhileBusy() {
        var count = 0
        ActionButton("Appliquer le profil", isBusy: true) { count += 1 }.press()
        XCTAssertEqual(count, 0)
        ActionButton("Appliquer le profil", isBusy: false) { count += 1 }.press()
        XCTAssertEqual(count, 1)
    }

    /// Un second appui pendant l'application ne lance pas une seconde application.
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
        let message = vm.applySuccess ?? "aucun message"
        XCTAssertNotNil(
            message.range(of: "à \\d{1,2}\u{A0}h\u{A0}\\d{2}$", options: .regularExpression), message)
    }
}

// MARK: - Connexion perdue

/// Drapeau lu par la sonde hors du fil principal.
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

    /// Trois relevés manqués signalent la perte. Un relevé reçu l'annule.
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
        XCTAssertTrue(condition(), "condition jamais atteinte")
    }
}
