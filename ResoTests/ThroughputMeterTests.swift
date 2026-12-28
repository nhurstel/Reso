import XCTest
@testable import Reso

// MARK: - ThroughputMeter

final class ThroughputMeterTests: XCTestCase {

    private let start = Date(timeIntervalSince1970: 1_000)

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    func testFirstReadingIsOnlyAReference() {
        var meter = ThroughputMeter()
        let rate = meter.record(InterfaceCounters(bytesIn: 5_000, bytesOut: 900), at: start)
        XCTAssertEqual(rate, .zero)
        XCTAssertEqual(meter.totalIn, 0)
    }

    func testRateUsesElapsedTime() {
        var meter = ThroughputMeter()
        meter.record(InterfaceCounters(bytesIn: 1_000, bytesOut: 100), at: start)
        let rate = meter.record(InterfaceCounters(bytesIn: 5_000, bytesOut: 500), at: at(2))
        XCTAssertEqual(rate.bytesIn, 2_000, accuracy: 0.01)
        XCTAssertEqual(rate.bytesOut, 200, accuracy: 0.01)
    }

    /// Le noyau expose des compteurs 32 bits : ils repassent par zéro tous les 4 Gio.
    func testCounterWrapAroundKeepsCounting() {
        var meter = ThroughputMeter()
        meter.record(InterfaceCounters(bytesIn: .max - 499, bytesOut: 0), at: start)
        let rate = meter.record(InterfaceCounters(bytesIn: 500, bytesOut: 0), at: at(1))
        XCTAssertEqual(rate.bytesIn, 1_000, accuracy: 0.01)
        XCTAssertEqual(meter.totalIn, 1_000)
    }

    func testTotalsGoBeyondFourGibibytes() {
        var meter = ThroughputMeter()
        let step: UInt32 = 2_000_000_000
        var counter: UInt32 = 0
        meter.record(InterfaceCounters(bytesIn: counter, bytesOut: 0), at: start)
        for second in 1...5 {
            counter = counter &+ step
            meter.record(InterfaceCounters(bytesIn: counter, bytesOut: 0), at: at(Double(second)))
        }
        XCTAssertEqual(meter.totalIn, 10_000_000_000)
    }

    /// Clé USB débranchée puis rebranchée : pas de pic fantôme au retour.
    func testMissingInterfaceStartsANewReference() {
        var meter = ThroughputMeter()
        meter.record(InterfaceCounters(bytesIn: 9_000, bytesOut: 9_000), at: start)
        XCTAssertEqual(meter.record(nil, at: at(1)), .zero)
        XCTAssertEqual(meter.record(InterfaceCounters(bytesIn: 50, bytesOut: 50), at: at(2)), .zero)
        let rate = meter.record(InterfaceCounters(bytesIn: 150, bytesOut: 50), at: at(3))
        XCTAssertEqual(rate.bytesIn, 100, accuracy: 0.01)
        XCTAssertEqual(meter.totalIn, 100)
    }

    /// Interface recréée entre deux lectures : les compteurs repartent de zéro, ce n'est pas un tour complet.
    func testCounterResetIsNotAWrapAround() {
        var meter = ThroughputMeter()
        meter.record(InterfaceCounters(bytesIn: 900_000, bytesOut: 0), at: start)
        XCTAssertEqual(meter.record(InterfaceCounters(bytesIn: 10, bytesOut: 0), at: at(1)), .zero)
        XCTAssertEqual(meter.totalIn, 0)
    }

    func testUnknownInterfaceHasNoCounters() {
        XCTAssertNil(InterfaceCounters.read("reso-inexistante0"))
        XCTAssertNotNil(InterfaceCounters.read("lo0"))
    }
}

// MARK: - Statistiques

extension MonitoringStatsTests {

    /// Régression : la soustraction de deux UInt64 faisait planter l'app.
    func testComputeSurvivesDecreasingCounters() {
        func sample(_ bytes: UInt64) -> MonitoringSample {
            MonitoringSample(
                timestamp: Date(), bytesIn: bytes, bytesOut: bytes, throughputIn: 0, throughputOut: 0,
                latency: nil, jitter: nil, packetLoss: 0, dnsResolutionTime: nil)
        }
        let stats = MonitoringStats.compute(from: [sample(5_000), sample(10)])
        XCTAssertEqual(stats.totalBytesIn, 0)
        XCTAssertEqual(stats.totalBytesOut, 0)
    }
}

// MARK: - MonitoringService avec une sonde simulée

final class MonitoringCollectionTests: XCTestCase {

    /// Compteurs scriptés, un par lecture ; le dernier se répète.
    private final class Script: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [InterfaceCounters?]
        init(_ values: [InterfaceCounters?]) { self.values = values }
        func next() -> InterfaceCounters? {
            lock.lock()
            defer { lock.unlock() }
            return values.count > 1 ? values.removeFirst() : values[0]
        }
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<400 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "condition jamais atteinte")
    }

    @MainActor
    func testInterfaceDisappearingDoesNotCrashNorInventTraffic() async {
        let script = Script([
            InterfaceCounters(bytesIn: 9_000, bytesOut: 9_000),
            nil,
            InterfaceCounters(bytesIn: 10, bytesOut: 10),
        ])
        let service = MonitoringService(
            probe: MonitoringProbe(counters: { _ in script.next() }, latency: { _ in 3 }, dnsTime: { nil }),
            interval: .milliseconds(10))
        service.start(interface: "en7", gateway: nil)
        await waitUntil { service.samples.count >= 4 }
        service.stop()
        XCTAssertEqual(service.stats5min.totalBytesIn, 0)
        XCTAssertEqual(service.stats5min.peakThroughputIn, 0)
        XCTAssertEqual(service.currentLatency, 3)
    }

    /// Une mesure lancée avant un redémarrage ne doit pas polluer la nouvelle session.
    @MainActor
    func testRestartIgnoresTheMeasureInProgress() async {
        let service = MonitoringService(
            probe: MonitoringProbe(
                counters: { _ in InterfaceCounters(bytesIn: 0, bytesOut: 0) },
                latency: { host in
                    if host == "10.0.0.1" { try? await Task.sleep(for: .milliseconds(200)); return 999 }
                    return 1
                },
                dnsTime: { nil }),
            interval: .milliseconds(10))
        service.start(interface: "en0", gateway: "10.0.0.1")
        try? await Task.sleep(for: .milliseconds(60))
        service.start(interface: "en1", gateway: "10.0.0.2")
        try? await Task.sleep(for: .milliseconds(300))
        service.stop()
        XCTAssertFalse(service.samples.isEmpty)
        XCTAssertFalse(service.samples.contains { $0.latency == 999 })
    }

    func testPingOutputParsing() {
        XCTAssertEqual(MonitoringProbe.parsePing("64 bytes from 1.1.1.1: icmp_seq=0 ttl=57 time=12.345 ms"), 12.345)
        XCTAssertNil(MonitoringProbe.parsePing("Request timeout for icmp_seq 0"))
    }

    func testDigOutputParsing() {
        XCTAssertEqual(MonitoringProbe.parseDig(";; Query time: 18 msec\n;; SERVER: 1.1.1.1#53"), 18)
        XCTAssertNil(MonitoringProbe.parseDig(";; connection timed out; no servers could be reached"))
    }
}
