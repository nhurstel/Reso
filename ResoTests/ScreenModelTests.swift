import XCTest
@testable import Reso

private func makeProfile(_ name: String, ip: String? = nil) -> NetworkProfile {
    var profile = NetworkProfile(name: name, interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
    if let ip {
        profile.ipMode = .staticIP
        profile.ipAddress = ip
    }
    return profile
}

// MARK: - Export

/// The exported file is not encrypted: no export path may write it without confirmation.
@MainActor
final class ExportConfirmationTests: XCTestCase {

    private func makeViewModel(_ profiles: [NetworkProfile]) -> ProfileViewModel {
        let store = ProfileStore(storage: .ephemeral())
        store.add(contentsOf: profiles)
        return ProfileViewModel(
            profileStore: store, historyStore: HistoryStore(storage: .ephemeral()),
            applier: .test(MockNetworkSetupExecutor()), networkService: .simulated { [] })
    }

    func testExportAllWaitsForConfirmation() {
        let vm = makeViewModel([makeProfile("Office"), makeProfile("Lab")])
        vm.exportAllProfiles()
        XCTAssertEqual(vm.pendingExport?.profiles.map(\.name), ["Office", "Lab"])
    }

    func testExportOneProfileWaitsForConfirmation() {
        let profile = makeProfile("Office")
        let vm = makeViewModel([profile, makeProfile("Lab")])
        vm.exportProfile(profile)
        XCTAssertEqual(vm.pendingExport?.profiles.map(\.name), ["Office"])
    }

    func testNothingToExport() {
        let vm = makeViewModel([])
        vm.exportAllProfiles()
        XCTAssertNil(vm.pendingExport)
    }
}

// MARK: - Comparison

final class ProfileComparisonTests: XCTestCase {

    func testIdenticalSettingsHaveNoDifference() {
        // The name identifies the profile: it is not a compared setting.
        let comparison = ProfileComparison(makeProfile("A"), makeProfile("B"))
        XCTAssertTrue(comparison.differences.isEmpty)
        XCTAssertFalse(comparison.rows.isEmpty)
    }

    func testManualAddressAgainstDHCP() {
        let comparison = ProfileComparison(makeProfile("A"), makeProfile("B", ip: "10.0.0.5"))
        let address = comparison.differences.first { $0.label == "IP address" }
        XCTAssertEqual(address?.first, "Automatic")
        XCTAssertEqual(address?.second, "10.0.0.5")
        XCTAssertTrue(comparison.differences.contains { $0.label == "IPv4 mode" })
    }
}

// MARK: - History

final class HistoryDayTests: XCTestCase {

    /// The date of a record is set when it is created: it is replaced in the JSON.
    private func snapshot(_ name: String, at date: Date) throws -> NetworkConfigSnapshot {
        let data = try JSONEncoder().encode(NetworkConfigSnapshot(profile: makeProfile(name), success: true))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["timestamp"] = date.timeIntervalSinceReferenceDate
        return try JSONDecoder().decode(
            NetworkConfigSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testGroupsByDayMostRecentFirst() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let noon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 5, day: 12, hour: 12)))
        let days = HistoryDay.grouped([
            try snapshot("veille", at: noon.addingTimeInterval(-86_400)),
            try snapshot("midi", at: noon),
            try snapshot("soir", at: noon.addingTimeInterval(3_600 * 8))
        ], calendar: calendar)
        XCTAssertEqual(days.map { $0.snapshots.map(\.profileName) }, [["soir", "midi"], ["veille"]])
        XCTAssertEqual(days.map(\.title), days.map { Measure.day($0.date) }, "absolute date, even on the same day")
    }
}

// MARK: - Keyboard navigation

final class NeighborTests: XCTestCase {

    func testStopsAtBothEnds() {
        let items = ["a", "b", "c"]
        XCTAssertEqual(items.neighbor(of: "a", offset: 1), "b")
        XCTAssertEqual(items.neighbor(of: "c", offset: 1), "c")
        XCTAssertEqual(items.neighbor(of: "a", offset: -1), "a")
    }

    func testStartsAtFirstWithoutSelection() {
        XCTAssertEqual(["a", "b"].neighbor(of: nil, offset: 1), "a")
        XCTAssertEqual(["a", "b"].neighbor(of: "absent", offset: 1), "a")
        XCTAssertNil([String]().neighbor(of: nil, offset: 1))
    }
}

// MARK: - Typing a number

final class NumberInputTests: XCTestCase {

    func testTypedNumberIsKeptWithinTheLimits() {
        let range = AppSettings.historyRange
        XCTAssertEqual(NumberInput.value(from: "137", in: range), 137)
        XCTAssertEqual(NumberInput.value(from: " 42 ", in: range), 42)
        XCTAssertEqual(NumberInput.value(from: "1", in: range), 5)
        XCTAssertEqual(NumberInput.value(from: "9999", in: range), 200)
    }

    /// The previous value is kept.
    func testInvalidTextIsIgnored() {
        for text in ["", "abc", "12,5", "99999999999999999999"] {
            XCTAssertNil(NumberInput.value(from: text, in: AppSettings.historyRange), text)
        }
    }
}
