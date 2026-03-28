import XCTest
@testable import Reso

// MARK: - WoLStore Tests

final class WoLStoreTests: XCTestCase {

    private var tempURL: URL!

    @MainActor
    override func setUpWithError() throws {
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempURL)
    }

    private func makeDevice(
        name: String = "PC",
        mac: String = "AA:BB:CC:DD:EE:FF",
        ip: String? = "192.168.1.10",
        broadcast: String = "192.168.1.255"
    ) -> WoLDevice {
        WoLDevice(
            name: name,
            macAddress: mac,
            ipAddress: ip,
            broadcastAddress: broadcast
        )
    }

    @MainActor
    func testAddDevice() {
        let store = WoLStore(storageURL: tempURL)
        let device = makeDevice()
        store.add(device)
        XCTAssertEqual(store.devices.count, 1)
        XCTAssertEqual(store.devices.first?.name, "PC")
    }

    @MainActor
    func testAddDuplicateMACRejected() {
        let store = WoLStore(storageURL: tempURL)
        store.add(makeDevice(name: "First", mac: "AA:BB:CC:DD:EE:FF"))
        store.add(makeDevice(name: "Second", mac: "AA:BB:CC:DD:EE:FF"))
        XCTAssertEqual(store.devices.count, 1)
        XCTAssertEqual(store.devices.first?.name, "First")
    }

    @MainActor
    func testAddDuplicateMACCaseInsensitive() {
        let store = WoLStore(storageURL: tempURL)
        store.add(makeDevice(name: "Upper", mac: "AA:BB:CC:DD:EE:FF"))
        store.add(makeDevice(name: "Lower", mac: "aa:bb:cc:dd:ee:ff"))
        XCTAssertEqual(store.devices.count, 1)
    }

    @MainActor
    func testDeleteDevice() {
        let store = WoLStore(storageURL: tempURL)
        let device = makeDevice()
        store.add(device)
        XCTAssertEqual(store.devices.count, 1)
        store.delete(device)
        XCTAssertEqual(store.devices.count, 0)
    }

    @MainActor
    func testUpdateName() {
        let store = WoLStore(storageURL: tempURL)
        let device = makeDevice(name: "OldName")
        store.add(device)
        store.updateName(device, name: "NewName")
        XCTAssertEqual(store.devices.first?.name, "NewName")
    }

    @MainActor
    func testRecordWake() {
        let store = WoLStore(storageURL: tempURL)
        let device = makeDevice()
        store.add(device)
        XCTAssertNil(store.devices.first?.lastWakeAt)
        store.recordWake(device)
        XCTAssertNotNil(store.devices.first?.lastWakeAt)
    }

    @MainActor
    func testMultipleDevices() {
        let store = WoLStore(storageURL: tempURL)
        store.add(makeDevice(name: "PC1", mac: "11:22:33:44:55:66"))
        store.add(makeDevice(name: "PC2", mac: "AA:BB:CC:DD:EE:FF"))
        store.add(makeDevice(name: "PC3", mac: "00:11:22:33:44:55"))
        XCTAssertEqual(store.devices.count, 3)
    }

    @MainActor
    func testDeleteNonExistentDeviceNoOp() {
        let store = WoLStore(storageURL: tempURL)
        store.add(makeDevice(name: "Exists", mac: "11:22:33:44:55:66"))
        let other = makeDevice(name: "Other", mac: "AA:BB:CC:DD:EE:FF")
        store.delete(other)
        XCTAssertEqual(store.devices.count, 1)
    }
}
