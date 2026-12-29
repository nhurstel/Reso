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

/// Le fichier exporté n'est pas chiffré : aucun chemin d'export ne doit l'écrire sans confirmation.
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
        let vm = makeViewModel([makeProfile("Bureau"), makeProfile("Labo")])
        vm.exportAllProfiles()
        XCTAssertEqual(vm.pendingExport?.profiles.map(\.name), ["Bureau", "Labo"])
    }

    func testExportOneProfileWaitsForConfirmation() {
        let profile = makeProfile("Bureau")
        let vm = makeViewModel([profile, makeProfile("Labo")])
        vm.exportProfile(profile)
        XCTAssertEqual(vm.pendingExport?.profiles.map(\.name), ["Bureau"])
    }

    func testNothingToExport() {
        let vm = makeViewModel([])
        vm.exportAllProfiles()
        XCTAssertNil(vm.pendingExport)
    }
}

// MARK: - Comparaison

final class ProfileComparisonTests: XCTestCase {

    func testIdenticalSettingsHaveNoDifference() {
        // Le nom identifie le profil : il n'est pas un réglage comparé.
        let comparison = ProfileComparison(makeProfile("A"), makeProfile("B"))
        XCTAssertTrue(comparison.differences.isEmpty)
        XCTAssertFalse(comparison.rows.isEmpty)
    }

    func testManualAddressAgainstDHCP() {
        let comparison = ProfileComparison(makeProfile("A"), makeProfile("B", ip: "10.0.0.5"))
        let address = comparison.differences.first { $0.label == "Adresse IP" }
        XCTAssertEqual(address?.first, "Automatique")
        XCTAssertEqual(address?.second, "10.0.0.5")
        XCTAssertTrue(comparison.differences.contains { $0.label == "Mode IPv4" })
    }
}

// MARK: - Historique

final class HistoryDayTests: XCTestCase {

    /// La date d'un enregistrement est fixée à sa création : elle est remplacée dans le JSON.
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
        XCTAssertEqual(days.map(\.title), days.map { Measure.day($0.date) }, "date absolue, même le jour même")
    }
}

// MARK: - Navigation au clavier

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

// MARK: - Saisie d'un nombre

final class NumberInputTests: XCTestCase {

    func testTypedNumberIsKeptWithinTheLimits() {
        let range = AppSettings.historyRange
        XCTAssertEqual(NumberInput.value(from: "137", in: range), 137)
        XCTAssertEqual(NumberInput.value(from: " 42 ", in: range), 42)
        XCTAssertEqual(NumberInput.value(from: "1", in: range), 5)
        XCTAssertEqual(NumberInput.value(from: "9999", in: range), 200)
    }

    /// La valeur précédente est conservée.
    func testInvalidTextIsIgnored() {
        for text in ["", "abc", "12,5", "99999999999999999999"] {
            XCTAssertNil(NumberInput.value(from: text, in: AppSettings.historyRange), text)
        }
    }
}
