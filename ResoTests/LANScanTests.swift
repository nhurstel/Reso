import Network
import XCTest
@testable import Reso

// MARK: - Ports

final class PortScannerTests: XCTestCase {

    /// Beyond the concurrency limit, pending results used to be dropped.
    func testEveryPortHasAResult() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { $0.cancel() }
        let ready = AsyncStream<UInt16> { stream in
            listener.stateUpdateHandler = { state in
                if case .ready = state { stream.yield(listener.port?.rawValue ?? 0); stream.finish() }
                if case .failed = state { stream.finish() }
            }
        }
        listener.start(queue: .global())
        defer { listener.cancel() }
        var port: UInt16?
        for await value in ready { port = value }
        let open = try XCTUnwrap(port)

        let ports = [(open, "Test")] + (1...12).map { (UInt16($0), "Closed") }
        let results = await PortScannerService.scan(
            host: "127.0.0.1", ports: ports, concurrency: 3, timeout: 0.5) { _, _ in }
        XCTAssertEqual(results.count, 13)
        XCTAssertEqual(results.filter(\.isOpen).map(\.port), [open])
    }
}

// MARK: - ARP table

final class ARPFilterTests: XCTestCase {

    /// "en1" used to accept the lines of "en10" too.
    func testInterfaceFilterIsExact() {
        let output = """
        ? (10.0.0.1) at aa:bb:cc:dd:ee:01 on en1 ifscope [ethernet]
        ? (10.0.0.2) at aa:bb:cc:dd:ee:02 on en10 ifscope [ethernet]
        """
        XCTAssertEqual(LANScannerService.parseARPOutput(output, filterInterface: "en1").map(\.ip), ["10.0.0.1"])
    }

    func testCancelledSweepStopsQuickly() async {
        // 192.0.2.0/24 is reserved for documentation: no host responds.
        let ips = (1...200).map { "192.0.2.\($0)" }
        let start = Date()
        let task = Task {
            await LANScannerService.pingSweep(ips: ips, concurrency: 4, onHostFound: { _, _ in }, onProgress: { _, _ in })
        }
        try? await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await task.value
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    @MainActor
    func testScannerUsesTheCurrentAddressOfTheInterface() async {
        let network = NetworkService.simulated {
            var wifi = NetworkInterface.mockWifi
            wifi.ipv4Address = "10.9.9.9"
            return [wifi]
        }
        let vm = LANScannerViewModel(networkService: network, wolStore: WoLStore(storage: .ephemeral()))
        XCTAssertNil(vm.selectedInterface)
        await network.reload()
        XCTAssertEqual(vm.subnetRangeDisplay, "10.9.9.9/24")
    }
}
