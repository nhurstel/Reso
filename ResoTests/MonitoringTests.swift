import XCTest
@testable import Reso

// MARK: - MonitoringSample Tests

final class MonitoringSampleTests: XCTestCase {

    func testFormatThroughputBytes() {
        XCTAssertEqual(MonitoringSample.formatThroughput(0), "0 B/s")
        XCTAssertEqual(MonitoringSample.formatThroughput(512), "512 B/s")
    }

    func testFormatThroughputKB() {
        XCTAssertEqual(MonitoringSample.formatThroughput(1024), "1.0 KB/s")
        XCTAssertEqual(MonitoringSample.formatThroughput(10240), "10.0 KB/s")
    }

    func testFormatThroughputMB() {
        XCTAssertEqual(MonitoringSample.formatThroughput(1_048_576), "1.0 MB/s")
    }

    func testFormatThroughputGB() {
        XCTAssertEqual(MonitoringSample.formatThroughput(1_073_741_824), "1.00 GB/s")
    }

    func testFormatDataVolume() {
        XCTAssertEqual(MonitoringSample.formatDataVolume(0), "0 B")
        XCTAssertEqual(MonitoringSample.formatDataVolume(1024), "1.0 KB")
        XCTAssertEqual(MonitoringSample.formatDataVolume(1_048_576), "1.0 MB")
        XCTAssertEqual(MonitoringSample.formatDataVolume(1_073_741_824), "1.00 GB")
    }

    func testFormatLatency() {
        XCTAssertEqual(MonitoringSample.formatLatency(nil), "—")
        XCTAssertEqual(MonitoringSample.formatLatency(0.5), "0.50 ms")
        XCTAssertEqual(MonitoringSample.formatLatency(1.0), "1.0 ms")
        XCTAssertEqual(MonitoringSample.formatLatency(25.3), "25.3 ms")
    }

    func testFormatDuration() {
        XCTAssertEqual(MonitoringSample.formatDuration(0), "0s")
        XCTAssertEqual(MonitoringSample.formatDuration(59), "59s")
        XCTAssertEqual(MonitoringSample.formatDuration(60), "1m 00s")
        XCTAssertEqual(MonitoringSample.formatDuration(3661), "1h 01m 01s")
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
        XCTAssertEqual(stats.qualityLabel, "Excellent")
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

    func testNetworkQualityEnum() {
        XCTAssertEqual(NetworkQuality(score: 95), .excellent)
        XCTAssertEqual(NetworkQuality(score: 80), .good)
        XCTAssertEqual(NetworkQuality(score: 60), .fair)
        XCTAssertEqual(NetworkQuality(score: 40), .degraded)
        XCTAssertEqual(NetworkQuality(score: 10), .poor)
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
