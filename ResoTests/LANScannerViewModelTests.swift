import XCTest
@testable import Reso

// MARK: - LAN scanner, from end to end (simulated network)

@MainActor
final class LANScannerViewModelTests: XCTestCase {

    // MARK: - Simulated network

    /// Value shared between the test and the closures of the scanner.
    private final class Box<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Value
        init(_ value: Value) { stored = value }
        var value: Value { lock.withLock { stored } }
        func update(_ change: (inout Value) -> Void) { lock.withLock { change(&stored) } }
    }

    private struct WakeRefused: LocalizedError { var errorDescription: String? { "no route" } }

    private func scanner(
        arp: [[LANScanner.ARPEntry]] = [[], []],
        answers: [(String, Double)] = [],
        names: [String: String] = [:],
        services: [String: [LANScanner.Service]] = [:]
    ) -> LANScanner {
        let arpReads = Box(arp)
        return LANScanner(
            readARPTable: { _ in
                var result: [LANScanner.ARPEntry] = []
                arpReads.update { if !$0.isEmpty { result = $0.removeFirst() } }
                return result
            },
            pingSweep: { ips, onHostFound, onProgress in
                for (ip, time) in answers { onHostFound(ip, time) }
                onProgress(ips.count, ips.count)
            },
            reverseLookup: { names[$0] },
            discoverServices: { services.values.flatMap { $0 } },
            resolveService: { name in services.first { $0.value.contains { $0.name == name } }?.key },
            wake: { _, _ in })
    }

    private func makeViewModel(
        _ scanner: LANScanner, mask: String? = "255.255.255.0", store: WoLStore? = nil
    ) async -> LANScannerViewModel {
        let network = NetworkService.simulated {
            var wifi = NetworkInterface.mockWifi   // 192.168.1.42
            wifi.subnetMask = mask
            return mask == nil ? [] : [wifi]
        }
        await network.reload()
        return LANScannerViewModel(
            networkService: network, wolStore: store ?? WoLStore(storage: .ephemeral()), scanner: scanner)
    }

    private func wait(until condition: () -> Bool) async {
        for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), "condition never met")
    }

    // MARK: - Scan

    func testScanCombinesEverySource() async {
        let vm = await makeViewModel(scanner(
            arp: [
                [("192.168.1.10", "aa:aa:aa:aa:aa:10", nil)],
                // Known only once the devices have been pinged.
                [("192.168.1.10", "ff:ff:ff:ff:ff:ff", nil), ("192.168.1.9", "aa:aa:aa:aa:aa:09", nil)],
            ],
            answers: [("192.168.1.10", 4), ("192.168.1.9", 2), ("192.168.1.100", 9)],
            names: ["192.168.1.10": "nas.example"],
            services: [
                "192.168.1.10": [("NAS", "_smb._tcp"), ("NAS", "_http._tcp")],
                "192.168.1.9": [("Printer", "_ipp._tcp")],
                "192.168.1.200": [("Elsewhere", "_ssh._tcp")],
            ]))
        vm.startScan()
        XCTAssertTrue(vm.isScanning)
        XCTAssertEqual(vm.totalCount, 254)
        await wait { !vm.isScanning }

        XCTAssertEqual(vm.sortedHosts.map(\.ipAddress), ["192.168.1.9", "192.168.1.10", "192.168.1.100"])
        XCTAssertEqual(vm.sortedHosts.map(\.macAddress), ["aa:aa:aa:aa:aa:09", "aa:aa:aa:aa:aa:10", nil])
        // The name of the local DNS comes before the Bonjour one.
        XCTAssertEqual(vm.sortedHosts.map(\.hostname), ["Printer.local", "nas.example", nil])
        XCTAssertEqual(vm.sortedHosts.map { $0.bonjourServices.sorted() }, [["_ipp._tcp"], ["_http._tcp", "_smb._tcp"], []])
        XCTAssertEqual(vm.reachableCount, 3)
        XCTAssertNotEqual(vm.durationDisplay, Measure.absent)
    }

    func testSortOrders() async {
        let vm = await makeViewModel(scanner(
            answers: [("192.168.1.10", 4), ("192.168.1.9", 2), ("192.168.1.100", 1)],
            names: ["192.168.1.10": "alpha", "192.168.1.9": "zulu", "192.168.1.100": "mike"]))
        vm.startScan()
        await wait { !vm.isScanning }
        vm.sortOrder = .byHostname
        XCTAssertEqual(vm.sortedHosts.map(\.hostname), ["alpha", "mike", "zulu"])
        vm.sortOrder = .byResponseTime
        XCTAssertEqual(vm.sortedHosts.map(\.responseTime), [1, 2, 4])
    }

    /// Stopping keeps what was found, and nothing is added afterwards.
    func testStopKeepsPartialResults() async {
        let isSweeping = Box(false)
        var slow = scanner(names: ["192.168.1.9": "late.example"])
        slow.pingSweep = { _, onHostFound, _ in
            onHostFound("192.168.1.9", 2)
            isSweeping.update { $0 = true }
            try? await Task.sleep(for: .seconds(30))
            onHostFound("192.168.1.10", 2)
        }
        let vm = await makeViewModel(slow)
        vm.startScan()
        await wait { isSweeping.value }
        vm.stopScan()
        XCTAssertFalse(vm.isScanning)
        XCTAssertEqual(vm.hosts.map(\.ipAddress), ["192.168.1.9"])
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(vm.hosts.map(\.ipAddress), ["192.168.1.9"])
        XCTAssertNil(vm.hosts.first?.hostname)
    }

    /// The last pings of a stopped scan used to move the progress of the next one.
    func testStoppedScanNoLongerReportsProgress() async {
        typealias Progress = @Sendable (Int, Int) -> Void
        let reports = Box<[Progress]>([])
        var slow = scanner()
        slow.pingSweep = { _, _, onProgress in
            reports.update { $0.append(onProgress) }
            try? await Task.sleep(for: .seconds(30))
        }
        let vm = await makeViewModel(slow)
        vm.startScan()
        await wait { reports.value.count == 1 }
        vm.stopScan()
        vm.startScan()
        await wait { reports.value.count == 2 }

        reports.value[1](10, 254)
        await wait { vm.scannedCount == 10 }
        reports.value[0](200, 254)
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(vm.scannedCount, 10)
        vm.stopScan()
    }

    func testScanWithoutInterfaceExplainsWhy() async {
        let vm = await makeViewModel(scanner(), mask: nil)
        vm.startScan()
        XCTAssertFalse(vm.isScanning)
        XCTAssertTrue(vm.errorMessage?.contains("no active interface") == true, vm.errorMessage ?? "nil")
    }

    func testLargeSubnetIsRefused() async {
        let vm = await makeViewModel(scanner(), mask: "255.255.0.0")
        XCTAssertTrue(vm.isSubnetTooLarge)
        vm.startScan()
        XCTAssertFalse(vm.isScanning)
        XCTAssertTrue(vm.errorMessage?.contains("/22") == true, vm.errorMessage ?? "nil")
    }

    // MARK: - Wake-on-LAN

    private func host(mac: String? = "aa:bb:cc:dd:ee:ff") -> LANHost {
        LANHost(
            ipAddress: "192.168.1.9", hostname: "nas.example", macAddress: mac, responseTime: 1,
            isReachable: true, bonjourServices: [], discoveredAt: Date())
    }

    func testWakeUsesTheBroadcastAddressOfTheSubnet() async {
        let sent = Box<[String]>([])
        var network = scanner()
        network.wake = { mac, broadcast in sent.update { $0.append("\(mac) \(broadcast)") } }
        let vm = await makeViewModel(network, mask: "255.255.254.0")
        vm.wakeHost(host(mac: nil))
        XCTAssertEqual(sent.value, [])
        vm.wakeHost(host())
        XCTAssertEqual(sent.value, ["aa:bb:cc:dd:ee:ff 192.168.1.255"])
        XCTAssertTrue(vm.wolMessage?.contains("nas.example") == true, vm.wolMessage ?? "nil")
    }

    func testSavedDeviceKeepsItsBroadcastAddressAndItsLastWake() async throws {
        let sent = Box<[String]>([])
        var network = scanner()
        network.wake = { _, broadcast in sent.update { $0.append(broadcast) } }
        let store = WoLStore(storage: .ephemeral())
        let vm = await makeViewModel(network, store: store)
        vm.saveAsWoLDevice(host())
        let device = try XCTUnwrap(store.devices.first)
        XCTAssertEqual(device.name, "nas.example")
        XCTAssertNil(device.lastWakeAt)
        vm.wakeDevice(device)
        XCTAssertEqual(sent.value, ["192.168.1.255"])
        XCTAssertNotNil(store.devices.first?.lastWakeAt)
    }

    /// A failure stays visible, and is not recorded as a wake.
    func testFailedWakeIsReported() async throws {
        let shouldFail = Box(true)
        var network = scanner()
        network.wake = { _, _ in if shouldFail.value { throw WakeRefused() } }
        let store = WoLStore(storage: .ephemeral())
        let vm = await makeViewModel(network, store: store)
        vm.wakeHost(host())
        XCTAssertEqual(vm.wolError, "Wake failed: no route")
        vm.wolError = nil
        vm.saveAsWoLDevice(host())
        let device = try XCTUnwrap(store.devices.first)
        vm.wakeDevice(device)
        XCTAssertEqual(vm.wolError, "Wake failed: no route")
        XCTAssertNil(store.devices.first?.lastWakeAt)

        shouldFail.update { $0 = false }
        vm.wakeDevice(device)
        XCTAssertNil(vm.wolError)
    }
}
