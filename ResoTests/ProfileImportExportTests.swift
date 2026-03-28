import XCTest
@testable import Reso

// MARK: - ProfileImportExportTests
// Tests de la logique de décodage — sans NSSavePanel/NSOpenPanel.
// On extrait la logique pure de décodage que importProfiles() appelle en interne.

final class ProfileImportExportDecodingTests: XCTestCase {

    // Helper : reproduit la logique de décodage interne de ProfileImportExport.importProfiles()
    // sans passer par le panel UI.
    private func decodeProfiles(from data: Data) throws -> [NetworkProfile] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let wrapper = try? decoder.decode(ProfileExportWrapper.self, from: data) {
            return wrapper.profiles
        }
        return try decoder.decode([NetworkProfile].self, from: data)
    }

    // Applique la réassignation UUID comme le fait importProfiles().
    private func reassignIDs(_ profiles: [NetworkProfile]) -> [NetworkProfile] {
        let now = Date()
        return profiles.map { original in
            var p = original
            p.id = UUID()
            p.createdAt = now
            p.updatedAt = now
            return p
        }
    }

    // MARK: - Format wrapper {"profiles": [...]}

    func test_decode_wrapperFormat_succeeds() throws {
        let profiles = [
            NetworkProfile(name: "Bureau", interfaceName: "en0", interfaceDisplayName: "Wi-Fi"),
            NetworkProfile(name: "Maison", interfaceName: "en1", interfaceDisplayName: "Ethernet"),
        ]
        let wrapper = ProfileExportWrapper(profiles: profiles)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(wrapper)

        let decoded = try decodeProfiles(from: data)

        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(decoded[0].name, "Bureau")
        XCTAssertEqual(decoded[1].name, "Maison")
    }

    func test_decode_wrapperFormat_preservesProfileFields() throws {
        var p = NetworkProfile(name: "Statique", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        p.ipMode = .staticIP
        p.ipAddress = "192.168.1.10"
        p.subnetMask = "255.255.255.0"
        p.gateway = "192.168.1.1"
        p.dnsServers = ["1.1.1.1", "8.8.8.8"]

        let wrapper = ProfileExportWrapper(profiles: [p])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(wrapper)

        let decoded = try decodeProfiles(from: data)

        XCTAssertEqual(decoded.first?.ipMode, .staticIP)
        XCTAssertEqual(decoded.first?.ipAddress, "192.168.1.10")
        XCTAssertEqual(decoded.first?.dnsServers, ["1.1.1.1", "8.8.8.8"])
    }

    // MARK: - Format tableau brut [...]

    func test_decode_rawArrayFormat_succeeds() throws {
        let profiles = [
            NetworkProfile(name: "VPN", interfaceName: "utun0", interfaceDisplayName: "VPN"),
        ]

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(profiles)

        let decoded = try decodeProfiles(from: data)

        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded.first?.name, "VPN")
        XCTAssertEqual(decoded.first?.interfaceName, "utun0")
    }

    func test_decode_rawArrayFormat_emptyArray() throws {
        let profiles: [NetworkProfile] = []
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(profiles)

        let decoded = try decodeProfiles(from: data)
        XCTAssertTrue(decoded.isEmpty)
    }

    // MARK: - Réassignation UUID à l'import

    func test_reassignIDs_givesNewUUIDs() throws {
        let original = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let originalId = original.id

        let reassigned = reassignIDs([original])

        XCTAssertEqual(reassigned.count, 1)
        XCTAssertNotEqual(reassigned.first?.id, originalId,
                          "L'import doit réassigner un nouvel UUID pour éviter les conflits")
    }

    func test_reassignIDs_allProfilesGetUniqueIDs() throws {
        let p1 = NetworkProfile(name: "A", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let p2 = NetworkProfile(name: "B", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let p3 = NetworkProfile(name: "C", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")

        let reassigned = reassignIDs([p1, p2, p3])
        let ids = reassigned.map { $0.id }
        let uniqueIds = Set(ids)

        XCTAssertEqual(uniqueIds.count, 3, "Chaque profil importé doit avoir un UUID unique")
    }

    func test_reassignIDs_doNotCollideWithOriginals() throws {
        let profile = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let originalIds = Set([profile.id])

        let reassigned = reassignIDs([profile])
        let newIds = Set(reassigned.map { $0.id })

        XCTAssertTrue(originalIds.isDisjoint(with: newIds),
                      "Les nouveaux IDs ne doivent pas coïncider avec les originaux")
    }

    // MARK: - Données corrompues → erreur

    func test_decode_corruptedData_throwsError() {
        let corruptedData = Data("ceci n'est pas du JSON valide {{{".utf8)

        XCTAssertThrowsError(
            try decodeProfiles(from: corruptedData),
            "Les données corrompues doivent lever une erreur de décodage"
        )
    }

    func test_decode_emptyData_throwsError() {
        let emptyData = Data()

        XCTAssertThrowsError(
            try decodeProfiles(from: emptyData),
            "Les données vides doivent lever une erreur de décodage"
        )
    }

    func test_decode_wrongJSONStructure_throwsError() {
        // Un JSON valide mais qui n'est pas un tableau ni un wrapper
        let json = """
        {"key": "value", "number": 42}
        """.data(using: .utf8)!

        XCTAssertThrowsError(
            try decodeProfiles(from: json),
            "Un JSON de mauvaise structure doit lever une erreur"
        )
    }

    // MARK: - ProfileExportWrapper — métadonnées

    func test_wrapperMetadata_version_isCorrect() throws {
        let wrapper = ProfileExportWrapper(profiles: [])
        XCTAssertEqual(wrapper.version, "1.0")
    }

    func test_wrapperMetadata_exportDate_isRecent() throws {
        let before = Date()
        let wrapper = ProfileExportWrapper(profiles: [])
        let after = Date()

        XCTAssertGreaterThanOrEqual(wrapper.exportDate, before)
        XCTAssertLessThanOrEqual(wrapper.exportDate, after)
    }

    func test_wrapperMetadata_roundtrip_preservesVersion() throws {
        let wrapper = ProfileExportWrapper(profiles: [])

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(wrapper)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ProfileExportWrapper.self, from: data)

        XCTAssertEqual(decoded.version, "1.0")
    }
}
