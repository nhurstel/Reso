import Network
import XCTest
@testable import Reso

// MARK: - Traceroute

final class TracerouteParserTests: XCTestCase {

    private func parse(_ lines: String...) -> [TracerouteHop] {
        var parser = TracerouteParser()
        lines.forEach { parser.consume($0) }
        return parser.hops
    }

    func testKeepsTheThreeMeasures() {
        let hops = parse(" 1  box (192.168.1.1)  1.234 ms  1.456 ms  1.789 ms")
        XCTAssertEqual(hops.first?.latencies, [1.234, 1.456, 1.789])
        XCTAssertEqual(hops.first?.hostname, "box")
        XCTAssertEqual(hops.first?.ip, "192.168.1.1")
    }

    /// Les mesures identiques étaient supprimées, ce qui faussait la moyenne.
    func testKeepsIdenticalMeasures() {
        XCTAssertEqual(parse(" 1  a (10.0.0.1)  2.0 ms  2.0 ms  5.0 ms").first?.averageLatency, 3)
    }

    /// Plusieurs routeurs au même saut : traceroute continue sur la ligne suivante, sans numéro.
    func testContinuationLinesBelongToThePreviousHop() {
        let hops = parse(
            " 4  a (10.0.0.1)  3.0 ms",
            "    b (10.0.0.2)  4.0 ms  5.0 ms",
            " 5  c (10.0.0.3)  6.0 ms  6.0 ms  6.0 ms")
        XCTAssertEqual(hops.map(\.number), [4, 5])
        XCTAssertEqual(hops[0].latencies, [3, 4, 5])
        XCTAssertEqual(hops[0].ip, "10.0.0.1")
    }

    func testTimeouts() {
        let hops = parse(" 2  * * *", " 3  * d (10.0.0.4)  7.5 ms *")
        XCTAssertTrue(hops[0].isTimeout)
        XCTAssertFalse(hops[1].isTimeout)
        XCTAssertEqual(hops[1].latencies, [7.5])
        XCTAssertEqual(hops[1].hostname, "d")
    }

    func testIgnoresHeaderAndWarnings() {
        XCTAssertEqual(parse(
            "traceroute to 8.8.8.8 (8.8.8.8), 30 hops max, 40 byte packets",
            "traceroute: Warning: google.com has multiple addresses", "").count, 0)
    }
}

// MARK: - Hôte saisi

final class DiagnosticHostTests: XCTestCase {

    /// `-` en tête serait lu comme une option par ping ou traceroute, `@` et `+` par dig.
    func testRejectsHostsReadAsOptions() {
        for host in ["-f", "--help", "@8.8.8.8", "+trace", "a b", "host/8"] {
            XCTAssertFalse(DiagnosticService.isValidHost(host), host)
        }
        XCTAssertTrue(DiagnosticService.isValidHost("2606:4700:4700::1111"))
    }

    @MainActor
    func testInvalidHostIsExplained() {
        let vm = DiagnosticViewModel()
        vm.pingHost = "-f"
        vm.startPing()
        XCTAssertFalse(vm.isPinging)
        // L'erreur s'affiche sous le champ, pas dans la sortie de la commande.
        XCTAssertNotNil(vm.pingError)
        XCTAssertTrue(vm.pingOutput.isEmpty)
    }

    /// Relancer juste après un arrêt mélangeait les sorties des deux commandes.
    @MainActor
    func testStoppedPingNoLongerWrites() async {
        let vm = DiagnosticViewModel()
        vm.pingHost = "127.0.0.1"
        vm.startPing()
        try? await Task.sleep(for: .milliseconds(100))
        vm.stopPing()
        let count = vm.pingOutput.count
        try? await Task.sleep(for: .milliseconds(1_100))
        XCTAssertEqual(vm.pingOutput.count, count)
        XCTAssertFalse(vm.isPinging)
    }
}

// MARK: - Ports

final class PortScannerTests: XCTestCase {

    /// Au-delà de la limite de concurrence, les résultats en attente étaient jetés.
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

        let ports = [(open, "Test")] + (1...12).map { (UInt16($0), "Fermé") }
        let results = await PortScannerService.scan(
            host: "127.0.0.1", ports: ports, concurrency: 3, timeout: 0.5) { _, _ in }
        XCTAssertEqual(results.count, 13)
        XCTAssertEqual(results.filter(\.isOpen).map(\.port), [open])
    }
}

// MARK: - Débit

final class SpeedTestTests: XCTestCase {

    /// Répond sans réseau : `/ok`, `/refused` (429), ou jamais (`/hang`).
    private final class Stub: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            guard let url = request.url, url.lastPathComponent != "hang" else { return }
            let status = url.lastPathComponent == "ok" ? 200 : 429
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
            else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(count: 50_000))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    private func download(_ path: String) async -> Double? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Stub.self]
        guard let url = URL(string: "https://test.invalid/\(path)") else { return nil }
        return await SpeedTestService.measureDownload(from: url, configuration: configuration) { _ in }
    }

    func testMeasuresASuccessfulDownload() async {
        let speed = await download("ok")
        XCTAssertGreaterThan(speed ?? 0, 0)
    }

    /// Un refus du serveur était mesuré comme un débit.
    func testHTTPErrorIsNotASpeed() async {
        let speed = await download("refused")
        XCTAssertNil(speed)
    }

    /// « Arrêter » laissait le téléchargement de 25 Mo se terminer.
    func testCancellationStopsTheDownload() async {
        let start = Date()
        let task = Task { await download("hang") }
        try? await Task.sleep(for: .milliseconds(100))
        task.cancel()
        let speed = await task.value
        XCTAssertNil(speed)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }
}

// MARK: - Table ARP

final class ARPFilterTests: XCTestCase {

    /// « en1 » acceptait aussi les lignes de « en10 ».
    func testInterfaceFilterIsExact() {
        let output = """
        ? (10.0.0.1) at aa:bb:cc:dd:ee:01 on en1 ifscope [ethernet]
        ? (10.0.0.2) at aa:bb:cc:dd:ee:02 on en10 ifscope [ethernet]
        """
        XCTAssertEqual(LANScannerService.parseARPOutput(output, filterInterface: "en1").map(\.ip), ["10.0.0.1"])
    }

    func testCancelledSweepStopsQuickly() async {
        // 192.0.2.0/24 est réservé à la documentation : aucun hôte ne répond.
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
