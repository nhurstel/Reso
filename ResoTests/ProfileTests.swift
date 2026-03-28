import XCTest
@testable import Reso

final class ProfileTests: XCTestCase {

    private var tempURL: URL!

    @MainActor
    override func setUpWithError() throws {
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempURL)
    }

    // MARK: - NetworkProfile

    func testProfileSnapshotFromInterface() {
        let iface = NetworkInterface.mockWifi
        let profile = NetworkProfile.snapshot(from: iface, named: "Test")

        XCTAssertEqual(profile.name, "Test")
        XCTAssertEqual(profile.interfaceName, "en0")
        XCTAssertEqual(profile.ipMode, .staticIP)
        XCTAssertEqual(profile.ipAddress, "192.168.1.42")
        XCTAssertEqual(profile.subnetMask, "255.255.255.0")
        XCTAssertEqual(profile.gateway, "192.168.1.1")
        XCTAssertEqual(profile.dnsServers, ["1.1.1.1", "8.8.8.8"])
    }

    func testProfileDHCPFromInactiveInterface() {
        let iface = NetworkInterface.mockEthernet
        let profile = NetworkProfile.snapshot(from: iface, named: "Ethernet")

        XCTAssertEqual(profile.ipMode, .dhcp)
        XCTAssertEqual(profile.ipAddress, "")
    }

    func testProfileIsValid() {
        var profile = NetworkProfile(name: "Valid", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        XCTAssertTrue(profile.isValid) // DHCP valide

        profile.ipMode = .staticIP
        profile.ipAddress = "192.168.1.10"
        profile.subnetMask = "255.255.255.0"
        XCTAssertTrue(profile.isValid)

        profile.ipAddress = "999.999.999.999"
        XCTAssertFalse(profile.isValid)
    }

    func testProfileInvalidWithEmptyName() {
        let profile = NetworkProfile(name: "", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        XCTAssertFalse(profile.isValid)
    }

    // MARK: - IPValidator

    func testIPv4Validation() {
        XCTAssertTrue(IPValidator.isValidIPv4("192.168.1.1"))
        XCTAssertTrue(IPValidator.isValidIPv4("0.0.0.0"))
        XCTAssertTrue(IPValidator.isValidIPv4("255.255.255.255"))
        XCTAssertFalse(IPValidator.isValidIPv4("256.0.0.1"))
        XCTAssertFalse(IPValidator.isValidIPv4("192.168.1"))
        XCTAssertFalse(IPValidator.isValidIPv4(""))
        XCTAssertFalse(IPValidator.isValidIPv4("abc.def.ghi.jkl"))
    }

    func testPrefixLength() {
        XCTAssertEqual(IPValidator.prefixLength(from: "255.255.255.0"), 24)
        XCTAssertEqual(IPValidator.prefixLength(from: "255.255.0.0"), 16)
        XCTAssertEqual(IPValidator.prefixLength(from: "255.0.0.0"), 8)
        XCTAssertEqual(IPValidator.prefixLength(from: "255.255.255.128"), 25)
        XCTAssertEqual(IPValidator.prefixLength(from: "255.255.255.252"), 30)
    }

    func testSameSubnet() {
        XCTAssertTrue(IPValidator.isInSameSubnet("192.168.1.1", "192.168.1.100", mask: "255.255.255.0"))
        XCTAssertFalse(IPValidator.isInSameSubnet("192.168.1.1", "192.168.2.1", mask: "255.255.255.0"))
        XCTAssertTrue(IPValidator.isInSameSubnet("10.0.0.1", "10.0.0.200", mask: "255.0.0.0"))
    }

    func testPrivateIPv4() {
        XCTAssertTrue("192.168.1.1".isPrivateIPv4)
        XCTAssertTrue("10.0.0.1".isPrivateIPv4)
        XCTAssertTrue("172.16.0.1".isPrivateIPv4)
        XCTAssertFalse("8.8.8.8".isPrivateIPv4)
        XCTAssertFalse("1.1.1.1".isPrivateIPv4)
    }

    func testCIDRNotation() {
        XCTAssertEqual("255.255.255.0".cidrNotation, "/24")
        XCTAssertEqual("255.255.0.0".cidrNotation, "/16")
        XCTAssertNil("not-an-ip".cidrNotation)
    }

    // MARK: - ProfileStore

    @MainActor
    func testProfileStoreCRUD() async {
        let store = ProfileStore(storageURL: tempURL)
        // Attendre que le load() asynchrone se termine
        try? await Task.sleep(for: .milliseconds(100))

        var p = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        store.add(p)
        XCTAssertEqual(store.profiles.count, 1)

        p.name = "Test modifié"
        store.update(p)
        XCTAssertEqual(store.profiles.first(where: { $0.id == p.id })?.name, "Test modifié")

        store.delete(p)
        XCTAssertEqual(store.profiles.count, 0)
    }

    @MainActor
    func testProfileStoreDuplicate() async {
        let store = ProfileStore(storageURL: tempURL)
        try? await Task.sleep(for: .milliseconds(100))

        let p = NetworkProfile(name: "Original", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        store.add(p)
        store.duplicate(p)

        XCTAssertEqual(store.profiles.count, 2)
        let copy = store.profiles.last!
        XCTAssertNotEqual(copy.id, p.id)
        XCTAssertTrue(copy.name.contains("copie"))
    }

    // MARK: - setDefault

    @MainActor
    func test_setDefault_setsTargetProfileAsDefault() async {
        let store = ProfileStore(storageURL: tempURL)
        try? await Task.sleep(for: .milliseconds(100))

        let p1 = NetworkProfile(name: "Bureau", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let p2 = NetworkProfile(name: "Maison", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let p3 = NetworkProfile(name: "VPN", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        store.add(p1)
        store.add(p2)
        store.add(p3)

        store.setDefault(p2)

        let updated = store.profiles
        XCTAssertFalse(updated.first(where: { $0.id == p1.id })?.isDefault ?? true,
                       "p1 ne doit pas être le défaut")
        XCTAssertTrue(updated.first(where: { $0.id == p2.id })?.isDefault ?? false,
                      "p2 doit être le défaut")
        XCTAssertFalse(updated.first(where: { $0.id == p3.id })?.isDefault ?? true,
                       "p3 ne doit pas être le défaut")
        XCTAssertEqual(store.defaultProfile?.id, p2.id)
    }

    @MainActor
    func test_setDefault_replacesExistingDefault() async {
        let store = ProfileStore(storageURL: tempURL)
        try? await Task.sleep(for: .milliseconds(100))

        let p1 = NetworkProfile(name: "A", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let p2 = NetworkProfile(name: "B", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        store.add(p1)
        store.add(p2)
        store.setDefault(p1)
        XCTAssertEqual(store.defaultProfile?.id, p1.id)

        store.setDefault(p2)
        XCTAssertEqual(store.defaultProfile?.id, p2.id)
        XCTAssertFalse(store.profiles.first(where: { $0.id == p1.id })?.isDefault ?? true,
                       "p1 ne doit plus être le défaut après réassignation")
    }

    // MARK: - toggleFavorite

    @MainActor
    func test_toggleFavorite_setsFavoriteWhenFalse() async {
        let store = ProfileStore(storageURL: tempURL)
        try? await Task.sleep(for: .milliseconds(100))

        let p = NetworkProfile(name: "Bureau", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        store.add(p)
        XCTAssertFalse(store.profiles.first(where: { $0.id == p.id })?.isFavorite ?? true)

        store.toggleFavorite(p)

        XCTAssertTrue(store.profiles.first(where: { $0.id == p.id })?.isFavorite ?? false,
                      "isFavorite doit être true après un premier toggle")
        XCTAssertEqual(store.favoriteProfiles.count, 1)
    }

    @MainActor
    func test_toggleFavorite_clearsFavoriteWhenTrue() async {
        let store = ProfileStore(storageURL: tempURL)
        try? await Task.sleep(for: .milliseconds(100))

        var p = NetworkProfile(name: "Bureau", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        p.isFavorite = true
        store.add(p)
        XCTAssertEqual(store.favoriteProfiles.count, 1)

        store.toggleFavorite(p)

        XCTAssertFalse(store.profiles.first(where: { $0.id == p.id })?.isFavorite ?? true,
                       "isFavorite doit être false après le deuxième toggle")
        XCTAssertTrue(store.favoriteProfiles.isEmpty)
    }

    @MainActor
    func test_toggleFavorite_doesNotAffectOtherProfiles() async {
        let store = ProfileStore(storageURL: tempURL)
        try? await Task.sleep(for: .milliseconds(100))

        let p1 = NetworkProfile(name: "A", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let p2 = NetworkProfile(name: "B", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        store.add(p1)
        store.add(p2)

        store.toggleFavorite(p1)

        XCTAssertTrue(store.profiles.first(where: { $0.id == p1.id })?.isFavorite ?? false)
        XCTAssertFalse(store.profiles.first(where: { $0.id == p2.id })?.isFavorite ?? true)
    }
}

// MARK: - EncryptionService Tests

final class EncryptionServiceTests: XCTestCase {

    func testEncryptDecryptRoundTrip() throws {
        let plaintext = "Hello, Reso! Ceci est un test de chiffrement.".data(using: .utf8)!
        let key = Data((0..<32).map { _ in UInt8.random(in: 0...255) })

        let encrypted = try EncryptionService.encrypt(plaintext, key: key)
        let decrypted = try EncryptionService.decrypt(encrypted, key: key)

        XCTAssertEqual(decrypted, plaintext)
    }

    func testEncryptedDataStartsWithMagic() throws {
        let plaintext = Data("test".utf8)
        let key = Data((0..<32).map { _ in UInt8.random(in: 0...255) })

        let encrypted = try EncryptionService.encrypt(plaintext, key: key)

        XCTAssertTrue(EncryptionService.isEncrypted(encrypted))
        XCTAssertEqual(encrypted[0], 0x52) // R
        XCTAssertEqual(encrypted[1], 0x45) // E
        XCTAssertEqual(encrypted[2], 0x53) // S
        XCTAssertEqual(encrypted[3], 0x4F) // O
    }

    func testIsEncryptedDetectsPlainJSON() {
        let json = Data("[{\"name\":\"test\"}]".utf8)
        XCTAssertFalse(EncryptionService.isEncrypted(json))
    }

    func testIsEncryptedWithEmptyData() {
        XCTAssertFalse(EncryptionService.isEncrypted(Data()))
    }

    func testDecryptWithWrongKeyFails() throws {
        let plaintext = Data("secret data".utf8)
        let key1 = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
        let key2 = Data((0..<32).map { _ in UInt8.random(in: 0...255) })

        let encrypted = try EncryptionService.encrypt(plaintext, key: key1)

        XCTAssertThrowsError(try EncryptionService.decrypt(encrypted, key: key2))
    }

    func testDecryptWithTruncatedDataFails() throws {
        let shortData = Data([0x52, 0x45, 0x53, 0x4F, 0x00, 0x01]) // Magic + version, pas assez
        let key = Data((0..<32).map { _ in UInt8.random(in: 0...255) })

        XCTAssertThrowsError(try EncryptionService.decrypt(shortData, key: key))
    }

    func testEncryptWithInvalidKeyLengthFails() {
        let plaintext = Data("test".utf8)
        let shortKey = Data((0..<16).map { _ in UInt8.random(in: 0...255) }) // 16 bytes != 32

        XCTAssertThrowsError(try EncryptionService.encrypt(plaintext, key: shortKey))
    }

    func testEncryptedDataLargerThanPlaintext() throws {
        let plaintext = Data("test".utf8)
        let key = Data((0..<32).map { _ in UInt8.random(in: 0...255) })

        let encrypted = try EncryptionService.encrypt(plaintext, key: key)

        // Header (18) + plaintext + tag (16)
        XCTAssertGreaterThan(encrypted.count, plaintext.count)
        XCTAssertEqual(encrypted.count, 18 + plaintext.count + 16)
    }
}

// MARK: - ProfileExportWrapper Tests

final class ProfileExportTests: XCTestCase {

    func testExportWrapperEncodeDecode() throws {
        let profiles = [
            NetworkProfile(name: "Bureau", interfaceName: "en0", interfaceDisplayName: "Wi-Fi"),
            NetworkProfile(name: "Maison", interfaceName: "en1", interfaceDisplayName: "Ethernet"),
        ]

        let wrapper = ProfileExportWrapper(profiles: profiles)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(wrapper)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ProfileExportWrapper.self, from: data)

        XCTAssertEqual(decoded.version, "1.0")
        XCTAssertEqual(decoded.profiles.count, 2)
        XCTAssertEqual(decoded.profiles[0].name, "Bureau")
        XCTAssertEqual(decoded.profiles[1].name, "Maison")
    }

    func testExportWrapperContainsMetadata() throws {
        let wrapper = ProfileExportWrapper(profiles: [])

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(wrapper)
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]

        XCTAssertNotNil(json["version"])
        XCTAssertNotNil(json["exportDate"])
        XCTAssertNotNil(json["appVersion"])
        XCTAssertNotNil(json["profiles"])
    }
}

// MARK: - NetworkConfigSnapshot Tests

final class HistoryTests: XCTestCase {

    private var tempURL: URL!

    @MainActor
    override func setUpWithError() throws {
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempURL)
    }

    func testSnapshotFromProfile() {
        var profile = NetworkProfile(name: "Test Profile", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        profile.ipMode = .staticIP
        profile.ipAddress = "192.168.1.100"
        profile.subnetMask = "255.255.255.0"
        profile.gateway = "192.168.1.1"
        profile.dnsServers = ["1.1.1.1", "8.8.8.8"]

        let snapshot = NetworkConfigSnapshot(profile: profile, success: true)

        XCTAssertEqual(snapshot.profileName, "Test Profile")
        XCTAssertEqual(snapshot.interfaceName, "en0")
        XCTAssertEqual(snapshot.ipMode, .staticIP)
        XCTAssertEqual(snapshot.ipAddress, "192.168.1.100")
        XCTAssertEqual(snapshot.dnsServers, ["1.1.1.1", "8.8.8.8"])
        XCTAssertTrue(snapshot.success)
        XCTAssertNil(snapshot.errorMessage)
    }

    func testSnapshotWithError() {
        let profile = NetworkProfile(name: "Fail", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let snapshot = NetworkConfigSnapshot(profile: profile, success: false, errorMessage: "Permission denied")

        XCTAssertFalse(snapshot.success)
        XCTAssertEqual(snapshot.errorMessage, "Permission denied")
    }

    func testSnapshotUniqueIDs() {
        let profile = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let s1 = NetworkConfigSnapshot(profile: profile, success: true)
        let s2 = NetworkConfigSnapshot(profile: profile, success: true)

        XCTAssertNotEqual(s1.id, s2.id)
    }

    @MainActor
    func testHistoryStoreRecordAndTrim() async {
        let store = HistoryStore(storageURL: tempURL)
        try? await Task.sleep(for: .milliseconds(100))

        let profile = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")

        // Enregistrer 25 entrées (max = 20)
        for i in 0..<25 {
            var p = profile
            p.name = "Profile \(i)"
            store.record(profile: p, success: i % 2 == 0)
        }

        // Vérifier le trim à 20
        XCTAssertEqual(store.snapshots.count, 20)

        // Le plus récent est en premier
        XCTAssertEqual(store.snapshots.first?.profileName, "Profile 24")
    }

    @MainActor
    func testHistoryStoreClear() async {
        let store = HistoryStore(storageURL: tempURL)
        try? await Task.sleep(for: .milliseconds(100))
        let profile = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        store.record(profile: profile, success: true)

        XCTAssertFalse(store.snapshots.isEmpty)

        store.clearHistory()
        XCTAssertTrue(store.snapshots.isEmpty)
    }

    func testSnapshotCodable() throws {
        let profile = NetworkProfile(name: "Codable Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let snapshot = NetworkConfigSnapshot(profile: profile, success: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(NetworkConfigSnapshot.self, from: data)

        XCTAssertEqual(decoded.id, snapshot.id)
        XCTAssertEqual(decoded.profileName, "Codable Test")
        XCTAssertTrue(decoded.success)
    }
}

// MARK: - AutoSwitch Tests

final class AutoSwitchTests: XCTestCase {

    func testProfileAutoSwitchDefaults() {
        let profile = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        XCTAssertFalse(profile.isAutoSwitchEnabled)
        XCTAssertTrue(profile.autoSwitchSSIDs.isEmpty)
        XCTAssertEqual(profile.autoSwitchDisplay, "Inactif")
    }

    func testProfileAutoSwitchDisplay() {
        var profile = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        XCTAssertEqual(profile.autoSwitchDisplay, "Inactif")

        profile.isAutoSwitchEnabled = true
        profile.autoSwitchSSIDs = ["HomeWiFi", "OfficeNet"]
        XCTAssertEqual(profile.autoSwitchDisplay, "HomeWiFi, OfficeNet")

        // Enabled mais vide → Inactif
        profile.autoSwitchSSIDs = []
        XCTAssertEqual(profile.autoSwitchDisplay, "Inactif")
    }

    func testProfileAutoSwitchCodableBackwardCompat() throws {
        // Simule un JSON ancien format sans champs AutoSwitch
        let json = """
        {
            "id": "12345678-1234-1234-1234-123456789012",
            "name": "Legacy",
            "interfaceName": "en0",
            "interfaceDisplayName": "Wi-Fi",
            "ipMode": "DHCP",
            "ipAddress": "",
            "subnetMask": "255.255.255.0",
            "gateway": "",
            "dnsServers": [],
            "searchDomains": [],
            "ipv6Mode": "Automatique",
            "isDefault": false,
            "createdAt": "2025-01-01T00:00:00Z",
            "updatedAt": "2025-01-01T00:00:00Z"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let profile = try decoder.decode(NetworkProfile.self, from: json)

        XCTAssertFalse(profile.isAutoSwitchEnabled)
        XCTAssertTrue(profile.autoSwitchSSIDs.isEmpty)
        XCTAssertEqual(profile.name, "Legacy")
        XCTAssertEqual(profile.ipMode, .dhcp)
    }

    func testProfileAutoSwitchCodableRoundTrip() throws {
        var profile = NetworkProfile(name: "Switch", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        profile.isAutoSwitchEnabled = true
        profile.autoSwitchSSIDs = ["MySSID", "OtherSSID"]

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(profile)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(NetworkProfile.self, from: data)

        XCTAssertTrue(decoded.isAutoSwitchEnabled)
        XCTAssertEqual(decoded.autoSwitchSSIDs, ["MySSID", "OtherSSID"])
        XCTAssertEqual(decoded.name, "Switch")
    }
}

// MARK: - AppError Tests

final class AppErrorTests: XCTestCase {

    func testAllErrorCasesHaveDescriptions() {
        let errors: [AppError] = [
            .profileNotFound(UUID()),
            .invalidProfile("test"),
            .persistenceError("test"),
            .networkReadError("test"),
            .networkApplyError("test"),
            .privilegeRequired,
            .helperInstallError("test"),
            .encryptionError("test"),
            .importError("test"),
            .diagnosticError("test"),
            .autoSwitchError("test"),
            .sudoersError("test"),
            .scannerError("test"),
            .proxyError("test"),
        ]

        for error in errors {
            XCTAssertNotNil(error.errorDescription, "Missing description for \(error)")
            XCTAssertFalse(error.errorDescription!.isEmpty, "Empty description for \(error)")
        }
    }
}

// MARK: - SudoersManager Tests

final class SudoersManagerTests: XCTestCase {

    func testSudoersFilePath() {
        XCTAssertEqual(SudoersManager.sudoersFilePath, "/etc/sudoers.d/reso")
    }

    func testIsConfiguredMatchesFileExistence() {
        // ARC-M9: isConfigured vérifie existence + présence du marqueur "# Reso".
        // Un fichier présent sans marqueur doit retourner false.
        let path = SudoersManager.sudoersFilePath
        let exists = FileManager.default.fileExists(atPath: path)
        if exists {
            let content = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            let hasMarker = content.contains("# Reso")
            XCTAssertEqual(SudoersManager.isConfigured, hasMarker,
                           "isConfigured doit être true seulement si le fichier contient # Reso")
        } else {
            XCTAssertFalse(SudoersManager.isConfigured,
                           "isConfigured doit être false si le fichier est absent")
        }
    }

    func testValidateSudoAccessDoesNotCrash() async throws {
        // Si sudoers est déjà configuré (fichier présent avec marqueur), le résultat
        // est indéterminé selon la config système — on skip.
        try XCTSkipIf(SudoersManager.isConfigured, "Sudoers already configured — result is system-dependent")
        // Sans sudoers correctement configuré, sudo -n peut échouer ou réussir
        // selon l'environnement CI — on vérifie uniquement que l'appel ne crash pas.
        _ = await SudoersManager.validateSudoAccess()
    }
}

// MARK: - ExecutionMode Tests

final class ExecutionModeTests: XCTestCase {

    func testExecutionModeRawValues() {
        XCTAssertEqual(ExecutionMode.sudo.rawValue, "sudo (NOPASSWD)")
        XCTAssertEqual(ExecutionMode.osascript.rawValue, "osascript (prompt admin)")
    }

    func testExecutionModeEquality() {
        XCTAssertEqual(ExecutionMode.sudo, ExecutionMode.sudo)
        XCTAssertNotEqual(ExecutionMode.sudo, ExecutionMode.osascript)
    }
}

// MARK: - PrivilegeViewModel Tests

final class PrivilegeViewModelTests: XCTestCase {

    @MainActor
    func testPrivilegeViewModelDefaults() {
        
        let applier = NetworkApplier()
        let privilegeVM = PrivilegeViewModel(applier: applier)

        // Sans helper XPC ni sudoers, needsPrivilegeSetup devrait être true
        // (sauf si le fichier sudoers existe déjà sur la machine de test)
        if !SudoersManager.isConfigured {
            XCTAssertTrue(privilegeVM.needsPrivilegeSetup)
            XCTAssertTrue(privilegeVM.showSudoersSetupBanner)
        }
        XCTAssertFalse(privilegeVM.isSettingUpSudoers)
    }

    @MainActor
    func testPrivilegeModeDefaultsToOsascript() {
        
        let applier = NetworkApplier()
        let privilegeVM = PrivilegeViewModel(applier: applier)

        // Sans sudo, le mode par défaut est osascript
        if !SudoersManager.isConfigured {
            XCTAssertEqual(privilegeVM.privilegeMode, .osascript)
        }
    }

    @MainActor
    func testDismissSudoersBanner() {
        
        let applier = NetworkApplier()
        let privilegeVM = PrivilegeViewModel(applier: applier)

        privilegeVM.showSudoersSetupBanner = true
        privilegeVM.dismissSudoersSetup()
        XCTAssertFalse(privilegeVM.showSudoersSetupBanner)
    }
}

// MARK: - ProfileViewModel Tests

final class ProfileViewModelTests: XCTestCase {

    @MainActor
    func testProfileViewModelDefaults() {
        let store = ProfileStore()
        let history = HistoryStore()
        
        let applier = NetworkApplier()
        let ns = NetworkService()
        let profileVM = ProfileViewModel(profileStore: store, historyStore: history, applier: applier, networkService: ns)

        XCTAssertNil(profileVM.selectedProfile)
        XCTAssertTrue(profileVM.selectedProfiles.isEmpty)
        XCTAssertFalse(profileVM.showProfileForm)
        XCTAssertNil(profileVM.profileToEdit)
        XCTAssertTrue(profileVM.searchText.isEmpty)
        XCTAssertFalse(profileVM.isApplying)
        XCTAssertNil(profileVM.applyError)
        XCTAssertNil(profileVM.applySuccess)
    }

    @MainActor
    func testProfileViewModelToggleSelection() {
        let store = ProfileStore()
        let history = HistoryStore()
        
        let applier = NetworkApplier()
        let ns = NetworkService()
        let profileVM = ProfileViewModel(profileStore: store, historyStore: history, applier: applier, networkService: ns)

        let profile = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")

        // Simple click — sélectionne
        profileVM.toggleProfileSelection(profile, extend: false)
        XCTAssertEqual(profileVM.selectedProfiles.count, 1)
        XCTAssertTrue(profileVM.selectedProfiles.contains(profile.id))
        XCTAssertEqual(profileVM.selectedProfile?.id, profile.id)

        // Cmd+click — désélectionne
        profileVM.toggleProfileSelection(profile, extend: true)
        XCTAssertTrue(profileVM.selectedProfiles.isEmpty)
    }

    @MainActor
    func testProfileViewModelMultiSelection() {
        let store = ProfileStore()
        let history = HistoryStore()
        
        let applier = NetworkApplier()
        let ns = NetworkService()
        let profileVM = ProfileViewModel(profileStore: store, historyStore: history, applier: applier, networkService: ns)

        let p1 = NetworkProfile(name: "A", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let p2 = NetworkProfile(name: "B", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")

        profileVM.toggleProfileSelection(p1, extend: false)
        profileVM.toggleProfileSelection(p2, extend: true)
        XCTAssertEqual(profileVM.selectedProfiles.count, 2)
    }

    // MARK: - Snapshot feedback

    @MainActor
    func testSnapshotShowsFeedback() {
        let store = ProfileStore()
        let history = HistoryStore()
        let applier = NetworkApplier()
        let ns = NetworkService()
        let profileVM = ProfileViewModel(profileStore: store, historyStore: history, applier: applier, networkService: ns)

        let iface = NetworkInterface.mockWifi
        profileVM.snapshotCurrentInterface(iface)

        XCTAssertNotNil(profileVM.applySuccess, "snapshotCurrentInterface doit déclencher applySuccess")
        XCTAssertTrue(profileVM.applySuccess?.contains("Wi-Fi") == true, "Le message doit inclure le nom de l'interface")
    }

    // MARK: - filteredProfiles

    @MainActor
    func test_filteredProfiles_emptySearch_returnsAll() async {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = ProfileStore(storageURL: tempURL)
        let history = HistoryStore(storageURL: tempURL.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString + ".json"))
        try? await Task.sleep(for: .milliseconds(100))

        let p1 = NetworkProfile(name: "Bureau", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let p2 = NetworkProfile(name: "Maison", interfaceName: "en1", interfaceDisplayName: "Ethernet")
        store.add(p1)
        store.add(p2)

        let applier = NetworkApplier()
        let ns = NetworkService()
        let vm = ProfileViewModel(profileStore: store, historyStore: history, applier: applier, networkService: ns)

        // Laisser le pipeline Combine émettre
        try? await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(vm.filteredProfiles.count, 2, "searchText vide → tous les profils")
    }

    @MainActor
    func test_filteredProfiles_searchOnName_filtersCorrectly() async {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = ProfileStore(storageURL: tempURL)
        let history = HistoryStore(storageURL: tempURL.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString + ".json"))
        try? await Task.sleep(for: .milliseconds(100))

        let p1 = NetworkProfile(name: "Bureau Alpha", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        let p2 = NetworkProfile(name: "Maison Beta", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        store.add(p1)
        store.add(p2)

        let applier = NetworkApplier()
        let ns = NetworkService()
        let vm = ProfileViewModel(profileStore: store, historyStore: history, applier: applier, networkService: ns)
        try? await Task.sleep(for: .milliseconds(50))

        vm.searchText = "Bureau"
        try? await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(vm.filteredProfiles.count, 1)
        XCTAssertEqual(vm.filteredProfiles.first?.name, "Bureau Alpha")
    }

    @MainActor
    func test_filteredProfiles_searchOnIP_filtersCorrectly() async {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = ProfileStore(storageURL: tempURL)
        let history = HistoryStore(storageURL: tempURL.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString + ".json"))
        try? await Task.sleep(for: .milliseconds(100))

        var p1 = NetworkProfile(name: "StaticIP", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        p1.ipMode = .staticIP
        p1.ipAddress = "10.0.0.5"
        let p2 = NetworkProfile(name: "DHCP", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        store.add(p1)
        store.add(p2)

        let applier = NetworkApplier()
        let ns = NetworkService()
        let vm = ProfileViewModel(profileStore: store, historyStore: history, applier: applier, networkService: ns)
        try? await Task.sleep(for: .milliseconds(50))

        vm.searchText = "10.0.0"
        try? await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(vm.filteredProfiles.count, 1)
        XCTAssertEqual(vm.filteredProfiles.first?.name, "StaticIP")
    }

    // MARK: - groupedProfiles

    @MainActor
    func test_groupedProfiles_favoritesSeparateFromRest() async {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = ProfileStore(storageURL: tempURL)
        let history = HistoryStore(storageURL: tempURL.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString + ".json"))
        try? await Task.sleep(for: .milliseconds(100))

        var fav = NetworkProfile(name: "Favori", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        fav.isFavorite = true
        let regular = NetworkProfile(name: "Ordinaire", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        store.add(fav)
        store.add(regular)

        let applier = NetworkApplier()
        let ns = NetworkService()
        let vm = ProfileViewModel(profileStore: store, historyStore: history, applier: applier, networkService: ns)
        try? await Task.sleep(for: .milliseconds(50))

        let groups = vm.groupedProfiles
        XCTAssertTrue(groups.contains(where: { $0.group == "Favoris" }),
                      "Un groupe 'Favoris' doit exister quand il y a des favoris")
        let favGroup = groups.first(where: { $0.group == "Favoris" })
        XCTAssertEqual(favGroup?.profiles.count, 1)
        XCTAssertEqual(favGroup?.profiles.first?.name, "Favori")
    }

    // MARK: - saveProfile

    @MainActor
    func test_saveProfile_newProfile_addsToStore() async {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = ProfileStore(storageURL: tempURL)
        let history = HistoryStore(storageURL: tempURL.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString + ".json"))
        try? await Task.sleep(for: .milliseconds(100))

        let applier = NetworkApplier()
        let ns = NetworkService()
        let vm = ProfileViewModel(profileStore: store, historyStore: history, applier: applier, networkService: ns)

        let newProfile = NetworkProfile(name: "Nouveau", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        // ID absent du store → branche création
        vm.saveProfile(newProfile)

        XCTAssertEqual(store.profiles.count, 1)
        XCTAssertEqual(store.profiles.first?.name, "Nouveau")
        XCTAssertFalse(vm.showProfileForm)
        XCTAssertEqual(vm.selectedProfile?.id, newProfile.id)
    }

    @MainActor
    func test_saveProfile_existingProfile_updatesStore() async {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = ProfileStore(storageURL: tempURL)
        let history = HistoryStore(storageURL: tempURL.deletingLastPathComponent()
            .appendingPathComponent(UUID().uuidString + ".json"))
        try? await Task.sleep(for: .milliseconds(100))

        var existing = NetworkProfile(name: "Initial", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        store.add(existing)

        let applier = NetworkApplier()
        let ns = NetworkService()
        let vm = ProfileViewModel(profileStore: store, historyStore: history, applier: applier, networkService: ns)

        existing.name = "Modifié"
        // ID présent dans le store → branche mise à jour
        vm.saveProfile(existing)

        XCTAssertEqual(store.profiles.count, 1, "Pas de doublon après mise à jour")
        XCTAssertEqual(store.profiles.first?.name, "Modifié")
        XCTAssertFalse(vm.showProfileForm)
    }
}

// MARK: - MainViewModel Coordinator Tests

final class MainViewModelCoordinatorTests: XCTestCase {

    @MainActor
    func testMainViewModelDefaults() {
        let vm = MainViewModel()
        XCTAssertEqual(vm.selectedSidebarItem, .interfaces)
        XCTAssertNil(vm.selectedInterface)
        XCTAssertFalse(vm.showAlert)
        XCTAssertTrue(vm.alertMessage.isEmpty)
    }

    @MainActor
    func testMainViewModelShowAlert() {
        let vm = MainViewModel()
        vm.showAlert("Test error")
        XCTAssertTrue(vm.showAlert)
        XCTAssertEqual(vm.alertMessage, "Test error")
    }

    @MainActor
    func testMainViewModelSubVMsExist() {
        let vm = MainViewModel()
        // Vérifie que les sub-VMs sont bien créés
        XCTAssertNotNil(vm.profileVM)
        XCTAssertNotNil(vm.privilegeVM)
        XCTAssertNotNil(vm.networkService)
        XCTAssertNotNil(vm.autoSwitchService)
    }
}

// MARK: - ProxyConfig Tests

final class ProxyConfigTests: XCTestCase {

    func testProxyConfigDefaults() {
        let proxy = ProxyConfig.none
        XCTAssertFalse(proxy.isEnabled)
        XCTAssertTrue(proxy.httpHost.isEmpty)
        XCTAssertTrue(proxy.httpPort.isEmpty)
        XCTAssertFalse(proxy.hasHTTP)
        XCTAssertFalse(proxy.hasHTTPS)
        XCTAssertFalse(proxy.hasSOCKS)
        XCTAssertFalse(proxy.hasPAC)
        XCTAssertFalse(proxy.hasBypass)
    }

    func testProxyConfigHTTPSReuse() {
        var proxy = ProxyConfig()
        proxy.httpHost = "proxy.local"
        proxy.httpPort = "8080"
        proxy.httpsReusesHTTP = true

        XCTAssertEqual(proxy.effectiveHTTPSHost, "proxy.local")
        XCTAssertEqual(proxy.effectiveHTTPSPort, "8080")
        XCTAssertTrue(proxy.hasHTTPS)

        proxy.httpsReusesHTTP = false
        proxy.httpsHost = "secure.local"
        proxy.httpsPort = "8443"

        XCTAssertEqual(proxy.effectiveHTTPSHost, "secure.local")
        XCTAssertEqual(proxy.effectiveHTTPSPort, "8443")
    }

    func testProxyDisplay() {
        var profile = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        XCTAssertEqual(profile.proxyDisplay, "Inactif")

        profile.proxy.isEnabled = true
        profile.proxy.httpHost = "proxy.local"
        profile.proxy.httpPort = "8080"
        XCTAssertTrue(profile.proxyDisplay.contains("HTTP"))
    }

    func testProxyDisplayMultipleTypes() {
        var profile = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        profile.proxy.isEnabled = true
        profile.proxy.httpHost = "proxy.local"
        profile.proxy.httpPort = "8080"
        profile.proxy.socksHost = "socks.local"
        profile.proxy.socksPort = "1080"

        let display = profile.proxyDisplay
        XCTAssertTrue(display.contains("HTTP"))
        XCTAssertTrue(display.contains("HTTPS")) // Reuses HTTP
        XCTAssertTrue(display.contains("SOCKS"))
    }

    func testProxyCodableRoundTrip() throws {
        var profile = NetworkProfile(name: "ProxyTest", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        profile.proxy = ProxyConfig(
            isEnabled: true,
            httpHost: "proxy.local",
            httpPort: "8080",
            httpsHost: "",
            httpsPort: "",
            httpsReusesHTTP: true,
            socksHost: "socks.local",
            socksPort: "1080",
            pacURL: "http://pac.local/proxy.pac",
            bypassDomains: "*.local, 192.168.0.0/16"
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(profile)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(NetworkProfile.self, from: data)

        XCTAssertTrue(decoded.proxy.isEnabled)
        XCTAssertEqual(decoded.proxy.httpHost, "proxy.local")
        XCTAssertEqual(decoded.proxy.httpPort, "8080")
        XCTAssertEqual(decoded.proxy.socksHost, "socks.local")
        XCTAssertEqual(decoded.proxy.pacURL, "http://pac.local/proxy.pac")
        XCTAssertTrue(decoded.proxy.httpsReusesHTTP)
    }

    func testProxyCodableBackwardCompat() throws {
        // Ancien JSON sans champs proxy ni ipv6Address
        let json = """
        {
            "id": "12345678-1234-1234-1234-123456789012",
            "name": "LegacyProxy",
            "interfaceName": "en0",
            "interfaceDisplayName": "Wi-Fi",
            "ipMode": "DHCP",
            "ipAddress": "",
            "subnetMask": "255.255.255.0",
            "gateway": "",
            "dnsServers": [],
            "searchDomains": [],
            "ipv6Mode": "Automatique",
            "isDefault": false,
            "createdAt": "2025-01-01T00:00:00Z",
            "updatedAt": "2025-01-01T00:00:00Z"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let profile = try decoder.decode(NetworkProfile.self, from: json)

        // Proxy défaut OK
        XCTAssertFalse(profile.proxy.isEnabled)
        XCTAssertTrue(profile.proxy.httpHost.isEmpty)

        // IPv6 défaut OK
        XCTAssertTrue(profile.ipv6Address.isEmpty)
        XCTAssertEqual(profile.ipv6PrefixLength, "64")
    }
}

// MARK: - IPv6 Manual Tests

final class IPv6ManualTests: XCTestCase {

    func testProfileIPv6ManualValidation() {
        var profile = NetworkProfile(name: "IPv6 Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        profile.ipv6Mode = .manual
        profile.ipv6Address = "2001:db8::1"
        profile.ipv6PrefixLength = "64"
        XCTAssertTrue(profile.isValid)

        profile.ipv6Address = "not-an-ipv6"
        XCTAssertFalse(profile.isValid)

        profile.ipv6Address = "2001:db8::1"
        profile.ipv6PrefixLength = "200"
        XCTAssertFalse(profile.isValid)

        profile.ipv6PrefixLength = "0"
        XCTAssertFalse(profile.isValid)

        profile.ipv6PrefixLength = "128"
        XCTAssertTrue(profile.isValid)
    }

    func testProfileIPv6AutomaticDoesNotValidateAddress() {
        var profile = NetworkProfile(name: "IPv6 Auto", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        profile.ipv6Mode = .automatic
        profile.ipv6Address = "" // Vide, pas de problème en mode auto
        XCTAssertTrue(profile.isValid)
    }

    func testIPv6Validation() {
        XCTAssertTrue(IPValidator.isValidIPv6("2001:db8::1"))
        XCTAssertTrue(IPValidator.isValidIPv6("::1"))
        XCTAssertTrue(IPValidator.isValidIPv6("fe80::1"))
        XCTAssertFalse(IPValidator.isValidIPv6(""))
        XCTAssertFalse(IPValidator.isValidIPv6("not-ipv6"))
        XCTAssertFalse(IPValidator.isValidIPv6("192.168.1.1"))
    }
}

// MARK: - Port Validation Tests

final class PortValidationTests: XCTestCase {

    func testPortValidation() {
        XCTAssertTrue(IPValidator.isValidPort("8080"))
        XCTAssertTrue(IPValidator.isValidPort("1"))
        XCTAssertTrue(IPValidator.isValidPort("65535"))
        XCTAssertFalse(IPValidator.isValidPort("0"))
        XCTAssertFalse(IPValidator.isValidPort("65536"))
        XCTAssertFalse(IPValidator.isValidPort("abc"))
        XCTAssertFalse(IPValidator.isValidPort(""))
    }
}

// MARK: - AppSettings Tests

final class AppSettingsTests: XCTestCase {

    func testDefaultValues() {
        XCTAssertEqual(AppSettings.defaultCooldown, 5)
        XCTAssertEqual(AppSettings.defaultMaxEntries, 20)
    }

    func testSettingsKeys() {
        // Vérifier que les clés sont bien préfixées
        XCTAssertTrue(AppSettings.launchAtLoginKey.hasPrefix("com.reso."))
        XCTAssertTrue(AppSettings.autoSwitchCooldownKey.hasPrefix("com.reso."))
        XCTAssertTrue(AppSettings.historyMaxEntriesKey.hasPrefix("com.reso."))
        XCTAssertTrue(AppSettings.appearanceModeKey.hasPrefix("com.reso."))
    }

    func testAppearanceModeColorScheme() {
        XCTAssertNil(AppearanceMode.auto.colorScheme)
        XCTAssertEqual(AppearanceMode.light.colorScheme, .light)
        XCTAssertEqual(AppearanceMode.dark.colorScheme, .dark)
    }

    func testAppearanceModeLabel() {
        XCTAssertEqual(AppearanceMode.auto.label, "Automatique")
        XCTAssertEqual(AppearanceMode.light.label, "Clair")
        XCTAssertEqual(AppearanceMode.dark.label, "Sombre")
    }

    func testAppearanceModeRawValueRoundTrip() {
        for mode in AppearanceMode.allCases {
            let decoded = AppearanceMode(rawValue: mode.rawValue)
            XCTAssertEqual(decoded, mode)
        }
    }

    func testCooldownReadFromUserDefaults() {
        let suite = "com.reso.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        // Pas de valeur → integer retourne 0
        let val = defaults.integer(forKey: AppSettings.autoSwitchCooldownKey)
        XCTAssertEqual(val, 0) // Fallback attendu vers defaultCooldown

        // Écrire une valeur custom
        defaults.set(15, forKey: AppSettings.autoSwitchCooldownKey)
        XCTAssertEqual(defaults.integer(forKey: AppSettings.autoSwitchCooldownKey), 15)
    }

    func testHistoryMaxEntriesReadFromUserDefaults() {
        let suite = "com.reso.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        // Pas de valeur → 0, fallback attendu vers defaultMaxEntries
        XCTAssertEqual(defaults.integer(forKey: AppSettings.historyMaxEntriesKey), 0)

        // Écrire une valeur custom
        defaults.set(50, forKey: AppSettings.historyMaxEntriesKey)
        XCTAssertEqual(defaults.integer(forKey: AppSettings.historyMaxEntriesKey), 50)
    }

    func testOnboardingKeyPrefix() {
        XCTAssertTrue(AppSettings.hasSeenOnboardingKey.hasPrefix("com.reso."))
    }
}

// MARK: - ProfileColor Tests

final class ProfileColorTests: XCTestCase {

    func testAllColorsHaveLabels() {
        for color in ProfileColor.allCases {
            XCTAssertFalse(color.label.isEmpty, "Missing label for \(color.rawValue)")
        }
    }

    func testAllColorsCount() {
        XCTAssertEqual(ProfileColor.allCases.count, 11)
    }

    func testDefaultColorIsBlue() {
        let profile = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        XCTAssertEqual(profile.color, "blue")
        XCTAssertEqual(profile.profileColor, .blue)
    }

    func testInvalidColorFallsBackToBlue() {
        var profile = NetworkProfile(name: "Test", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        profile.color = "neon-pink"
        XCTAssertEqual(profile.profileColor, .blue)
    }

    func testColorCodableBackwardCompat() throws {
        // JSON ancien format sans champ "color"
        let json = """
        {
            "id": "12345678-1234-1234-1234-123456789012",
            "name": "NoColor",
            "interfaceName": "en0",
            "interfaceDisplayName": "Wi-Fi",
            "ipMode": "DHCP",
            "ipAddress": "",
            "subnetMask": "255.255.255.0",
            "gateway": "",
            "dnsServers": [],
            "searchDomains": [],
            "ipv6Mode": "Automatique",
            "isDefault": false,
            "createdAt": "2025-01-01T00:00:00Z",
            "updatedAt": "2025-01-01T00:00:00Z"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let profile = try decoder.decode(NetworkProfile.self, from: json)

        XCTAssertEqual(profile.color, "blue")
        XCTAssertEqual(profile.profileColor, .blue)
    }

    func testColorCodableRoundTrip() throws {
        var profile = NetworkProfile(name: "Purple", interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        profile.color = "purple"

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(profile)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(NetworkProfile.self, from: data)

        XCTAssertEqual(decoded.color, "purple")
        XCTAssertEqual(decoded.profileColor, .purple)
    }

    func testColorIdentifiable() {
        for color in ProfileColor.allCases {
            XCTAssertEqual(color.id, color.rawValue)
        }
    }
}

// MARK: - NetworkInterface Tests

final class NetworkInterfaceTests: XCTestCase {

    func testMockWifiBSDName() {
        let iface = NetworkInterface.mockWifi
        XCTAssertEqual(iface.bsdName, "en0")
        XCTAssertEqual(iface.displayName, "Wi-Fi")
        XCTAssertEqual(iface.type, .wifi)
    }

    func testMockEthernetBSDName() {
        let iface = NetworkInterface.mockEthernet
        XCTAssertEqual(iface.bsdName, "en1")
        XCTAssertEqual(iface.displayName, "Ethernet")
        XCTAssertEqual(iface.type, .ethernet)
    }

    func testInterfaceTypeIcons() {
        XCTAssertEqual(NetworkInterface.InterfaceType.wifi.icon, "wifi")
        XCTAssertEqual(NetworkInterface.InterfaceType.ethernet.icon, "cable.connector")
        XCTAssertEqual(NetworkInterface.InterfaceType.vpn.icon, "lock.shield")
    }

    func testInterfaceSortOrder() {
        XCTAssertLessThan(NetworkInterface.InterfaceType.wifi.sortOrder, NetworkInterface.InterfaceType.ethernet.sortOrder)
        XCTAssertLessThan(NetworkInterface.InterfaceType.ethernet.sortOrder, NetworkInterface.InterfaceType.vpn.sortOrder)
    }

    func testInterfaceDisplays() {
        let active = NetworkInterface.mockWifi
        XCTAssertEqual(active.ipDisplay, "192.168.1.42")
        XCTAssertFalse(active.subnetDisplay.isEmpty)
        XCTAssertEqual(active.dnsDisplay, "1.1.1.1, 8.8.8.8")

        let inactive = NetworkInterface.mockEthernet
        XCTAssertEqual(inactive.ipDisplay, "—")
    }
}

// MARK: - HistoryStore Encryption Tests

final class HistoryStoreEncryptionTests: XCTestCase {

    func testEncryptionServiceRoundTripWithHistoryData() throws {
        // Simule le même pattern que HistoryStore utilise
        let snapshot = NetworkConfigSnapshot(
            profile: NetworkProfile(name: "TestEnc", interfaceName: "en0", interfaceDisplayName: "Wi-Fi"),
            success: true,
            errorMessage: nil
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode([snapshot])

        let key = try KeychainService.getOrCreateKey()
        let encrypted = try EncryptionService.encrypt(jsonData, key: key)

        XCTAssertTrue(EncryptionService.isEncrypted(encrypted))
        XCTAssertFalse(EncryptionService.isEncrypted(jsonData))

        let decrypted = try EncryptionService.decrypt(encrypted, key: key)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode([NetworkConfigSnapshot].self, from: decrypted)

        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded.first?.profileName, "TestEnc")
        XCTAssertTrue(decoded.first?.success ?? false)
    }
}

// MARK: - Anti-Injection Validation Tests
// Note: Les tests de validation de caractères interdits via validateArgument() sont dans
// NetworkApplierTests (testAllForbiddenCharsRejected, testValidateArgumentRejects*).
// Ce fichier ne contient que les tests spécifiques à ProfileFormViewModel.

final class AntiInjectionTests: XCTestCase {

    // MARK: - Proxy port validation

    @MainActor
    func testProxyHostWithEmptyPortIsInvalid() async throws {
        let vm = ProfileFormViewModel()
        vm.name = "Test"
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"
        vm.proxyEnabled = true
        vm.proxyHTTPHost = "proxy.example.com"
        vm.proxyHTTPPort = ""
        XCTAssertFalse(vm.isValid, "Un hôte proxy sans port ne doit pas être valide")
    }

    @MainActor
    func testProxyHostWithValidPortIsValid() async throws {
        let vm = ProfileFormViewModel()
        vm.name = "Test"
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"
        vm.proxyEnabled = true
        vm.proxyHTTPHost = "proxy.example.com"
        vm.proxyHTTPPort = "8080"
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(vm.isValid, "Un hôte proxy avec port valide doit être valide")
    }

    @MainActor
    func testProxySOCKSHostWithEmptyPortIsInvalid() async throws {
        let vm = ProfileFormViewModel()
        vm.name = "Test"
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"
        vm.proxyEnabled = true
        vm.proxySOCKSHost = "socks.example.com"
        vm.proxySOCKSPort = ""
        XCTAssertFalse(vm.isValid, "Un hôte SOCKS sans port ne doit pas être valide")
    }

    @MainActor
    func testProxyDisabledWithEmptyPortIsValid() async throws {
        let vm = ProfileFormViewModel()
        vm.name = "Test"
        vm.selectedInterfaceName = "en0"
        vm.selectedInterfaceDisplayName = "Wi-Fi"
        vm.proxyEnabled = false
        vm.proxyHTTPHost = "proxy.example.com"
        vm.proxyHTTPPort = ""
        XCTAssertTrue(vm.isValid, "Proxy désactivé — les champs port ne doivent pas bloquer")
    }
}
