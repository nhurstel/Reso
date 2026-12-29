import XCTest
@testable import Reso

// MARK: - MonitoringSample Tests

final class MonitoringSampleTests: XCTestCase {

    // Virgule décimale et espace insécable avant l'unité, quelle que soit la langue du Mac.

    func testFormatThroughputBytes() {
        XCTAssertEqual(MonitoringSample.formatThroughput(0), "0\u{A0}o/s")
        XCTAssertEqual(MonitoringSample.formatThroughput(512), "512\u{A0}o/s")
    }

    /// Puissances de 1 000 : 1 ko vaut 1 000 octets.
    func testFormatThroughputUnits() {
        XCTAssertEqual(MonitoringSample.formatThroughput(999), "999\u{A0}o/s")
        XCTAssertEqual(MonitoringSample.formatThroughput(1_000), "1,0\u{A0}ko/s")
        XCTAssertEqual(MonitoringSample.formatThroughput(10_000), "10,0\u{A0}ko/s")
        XCTAssertEqual(MonitoringSample.formatThroughput(1_000_000), "1,0\u{A0}Mo/s")
        XCTAssertEqual(MonitoringSample.formatThroughput(1_000_000_000), "1,00\u{A0}Go/s")
    }

    func testFormatDataVolume() {
        XCTAssertEqual(MonitoringSample.formatDataVolume(0), "0\u{A0}o")
        XCTAssertEqual(MonitoringSample.formatDataVolume(1_000), "1,0\u{A0}ko")
        XCTAssertEqual(MonitoringSample.formatDataVolume(1_000_000), "1,0\u{A0}Mo")
        XCTAssertEqual(MonitoringSample.formatDataVolume(1_000_000_000), "1,00\u{A0}Go")
    }

    func testFormatLatency() {
        XCTAssertEqual(MonitoringSample.formatLatency(nil), Measure.absent)
        XCTAssertEqual(MonitoringSample.formatLatency(0.5), "0,50\u{A0}ms")
        XCTAssertEqual(MonitoringSample.formatLatency(1.0), "1,0\u{A0}ms")
        XCTAssertEqual(MonitoringSample.formatLatency(25.3), "25,3\u{A0}ms")
    }
}

// MARK: - MonitoringStats Tests

final class MonitoringStatsTests: XCTestCase {

    private func makeSample(
        throughputIn: Double = 0,
        throughputOut: Double = 0,
        latency: Double? = 5.0,
        jitter: Double? = 1.0,
        timestamp: Date = Date(),
        bytesIn: UInt64 = 0,
        bytesOut: UInt64 = 0
    ) -> MonitoringSample {
        MonitoringSample(
            timestamp: timestamp,
            bytesIn: bytesIn,
            bytesOut: bytesOut,
            throughputIn: throughputIn,
            throughputOut: throughputOut,
            latency: latency,
            jitter: jitter,
            packetLoss: 0,
            dnsResolutionTime: nil
        )
    }

    func testComputeEmptySamples() {
        let stats = MonitoringStats.compute(from: [])
        XCTAssertNil(stats.avgLatency)
        XCTAssertNil(stats.minLatency)
        XCTAssertNil(stats.maxLatency)
        XCTAssertEqual(stats.avgThroughputIn, 0)
        XCTAssertEqual(stats.sampleCount, 0)
        XCTAssertEqual(stats.duration, 0)
        XCTAssertEqual(stats.qualityScore, 0)
    }

    func testComputeLatencyStats() {
        let samples = [
            makeSample(latency: 10),
            makeSample(latency: 20),
            makeSample(latency: 30),
        ]
        let stats = MonitoringStats.compute(from: samples)
        XCTAssertEqual(stats.avgLatency!, 20, accuracy: 0.01)
        XCTAssertEqual(stats.minLatency!, 10, accuracy: 0.01)
        XCTAssertEqual(stats.maxLatency!, 30, accuracy: 0.01)
    }

    func testComputeThroughputStats() {
        let samples = [
            makeSample(throughputIn: 1000, throughputOut: 500),
            makeSample(throughputIn: 3000, throughputOut: 1500),
        ]
        let stats = MonitoringStats.compute(from: samples)
        XCTAssertEqual(stats.avgThroughputIn, 2000, accuracy: 0.01)
        XCTAssertEqual(stats.avgThroughputOut, 1000, accuracy: 0.01)
        XCTAssertEqual(stats.peakThroughputIn, 3000, accuracy: 0.01)
        XCTAssertEqual(stats.peakThroughputOut, 1500, accuracy: 0.01)
    }

    func testComputeDuration() {
        let now = Date()
        let samples = [
            makeSample(timestamp: now.addingTimeInterval(-60)),
            makeSample(timestamp: now),
        ]
        let stats = MonitoringStats.compute(from: samples)
        XCTAssertEqual(stats.duration, 60, accuracy: 0.1)
    }

    func testComputePacketLoss() {
        let samples = [
            makeSample(latency: 10),
            makeSample(latency: nil),   // timeout
            makeSample(latency: 15),
            makeSample(latency: nil),   // timeout
        ]
        let stats = MonitoringStats.compute(from: samples)
        XCTAssertEqual(stats.packetLoss, 0.5, accuracy: 0.01)
    }

    func testQualityScoreExcellent() {
        let samples = [makeSample(latency: 5, jitter: 1)]
        let stats = MonitoringStats.compute(from: samples)
        XCTAssertGreaterThanOrEqual(stats.qualityScore, 90)
    }

    func testQualityScoreDegradedHighLatency() {
        let samples = [makeSample(latency: 250, jitter: 60)]
        let stats = MonitoringStats.compute(from: samples)
        XCTAssertLessThan(stats.qualityScore, 50)
    }

    func testQualityScoreWithPacketLoss() {
        // All timeouts = max packet loss penalty
        let samples = [
            makeSample(latency: nil, jitter: nil),
            makeSample(latency: nil, jitter: nil),
        ]
        let stats = MonitoringStats.compute(from: samples)
        XCTAssertLessThanOrEqual(stats.qualityScore, 65) // -35 for packet loss
    }
}

// MARK: - Seuils et échelle des graphiques

final class MeasureLevelTests: XCTestCase {

    func testLatencyLevels() {
        XCTAssertEqual(MeasureLevel.latency(nil), .empty)
        XCTAssertEqual(MeasureLevel.latency(19.9), .normal)
        XCTAssertEqual(MeasureLevel.latency(20), .alert)
        XCTAssertEqual(MeasureLevel.latency(100), .critical)
    }

    func testJitterAndPacketLossLevels() {
        XCTAssertEqual(MeasureLevel.jitter(4.9), .normal)
        XCTAssertEqual(MeasureLevel.jitter(5), .alert)
        XCTAssertEqual(MeasureLevel.jitter(20), .critical)
        XCTAssertEqual(MeasureLevel.packetLoss(0), .normal)
        XCTAssertEqual(MeasureLevel.packetLoss(0.01), .alert)
        XCTAssertEqual(MeasureLevel.packetLoss(0.05), .critical)
    }

    func testMostSevereLevelIsMinimum() {
        XCTAssertEqual([StatusLevel.normal, .critical, .empty, .alert].min(), .critical)
    }
}

final class ChartScaleTests: XCTestCase {

    func testCeilingIsRound() {
        XCTAssertEqual(ChartScale.ceiling(0), 1)
        XCTAssertEqual(ChartScale.ceiling(22), 50)
        XCTAssertEqual(ChartScale.ceiling(100), 100)
        XCTAssertEqual(ChartScale.ceiling(620), 1000)
        XCTAssertEqual(ChartScale.ceiling(1.5e6), 2e6)
    }

    func testSpreadSeparatesLabelsWithinLimit() {
        XCTAssertEqual(ChartScale.spread([10, 50], gap: 16, limit: 100), [10, 50])
        XCTAssertEqual(ChartScale.spread([10, 12, 14], gap: 16, limit: 100), [10, 26, 42])
        // Le bas est atteint : seuls les libellés voisins remontent.
        XCTAssertEqual(ChartScale.spread([10, 95, 98], gap: 16, limit: 100), [10, 84, 100])
        XCTAssertEqual(ChartScale.spread([], gap: 16, limit: 100), [])
    }
}

// MARK: - MonitoringService Tests

final class MonitoringServiceTests: XCTestCase {

    private var service: MonitoringService!

    @MainActor
    override func setUp() {
        service = MonitoringService()
    }

    @MainActor
    override func tearDown() {
        service.stop()
        service = nil
    }

    @MainActor
    func testStartStopLifecycle() {
        XCTAssertFalse(service.isMonitoring)
        XCTAssertNil(service.startedAt)

        service.start(interface: "en0", gateway: "192.168.1.1")
        XCTAssertTrue(service.isMonitoring)
        XCTAssertNotNil(service.startedAt)
        XCTAssertEqual(service.monitoredInterface, "en0")
        XCTAssertEqual(service.monitoredGateway, "192.168.1.1")

        service.stop()
        XCTAssertFalse(service.isMonitoring)
        XCTAssertNil(service.startedAt)
    }

    @MainActor
    func testStartClearsExistingData() {
        service.start(interface: "en0", gateway: nil)
        // Start again — should reset
        service.start(interface: "en1", gateway: "10.0.0.1")
        XCTAssertEqual(service.monitoredInterface, "en1")
        XCTAssertTrue(service.samples.isEmpty)
    }

    @MainActor
    func testComputedSamplesEmpty() {
        XCTAssertEqual(service.currentThroughputIn, 0)
        XCTAssertEqual(service.currentThroughputOut, 0)
        XCTAssertNil(service.currentLatency)
        XCTAssertNil(service.currentJitter)
        XCTAssertEqual(service.currentPacketLoss, 0)
        XCTAssertEqual(service.uptime, 0)
    }
}
