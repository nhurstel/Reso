import Darwin
import Foundation

// MARK: - InterfaceCounters

/// Bytes exchanged by an interface since it came up.
/// `if_data` exposes them on 32 bits: they wrap around every 4 GiB.
struct InterfaceCounters: Equatable, Sendable {
    let bytesIn: UInt32
    let bytesOut: UInt32

    /// Nil if the interface does not exist (adapter unplugged, VPN closed).
    static func read(_ interface: String) -> InterfaceCounters? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return nil }
        defer { freeifaddrs(head) }

        for entry in sequence(first: head, next: { $0?.pointee.ifa_next }) {
            guard let item = entry?.pointee else { break }
            guard let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  String(cString: item.ifa_name) == interface,
                  let data = item.ifa_data?.assumingMemoryBound(to: if_data.self) else { continue }
            return InterfaceCounters(bytesIn: data.pointee.ifi_ibytes, bytesOut: data.pointee.ifi_obytes)
        }
        return nil
    }
}

// MARK: - ThroughputMeter

/// Turns successive counter readings into throughput and total volume.
struct ThroughputMeter {

    struct Rate: Equatable {
        var bytesIn: Double
        var bytesOut: Double
        static let zero = Rate(bytesIn: 0, bytesOut: 0)
    }

    private(set) var totalIn: UInt64 = 0
    private(set) var totalOut: UInt64 = 0
    private var previous: (counters: InterfaceCounters, date: Date)?

    /// - Parameter counters: nil if the interface is gone; the next reading becomes the reference.
    @discardableResult
    mutating func record(_ counters: InterfaceCounters?, at date: Date) -> Rate {
        defer { previous = counters.map { ($0, date) } }
        guard let counters, let previous else { return .zero }
        let elapsed = date.timeIntervalSince(previous.date)
        guard elapsed > 0 else { return .zero }

        let deltaIn = Self.delta(from: previous.counters.bytesIn, to: counters.bytesIn)
        let deltaOut = Self.delta(from: previous.counters.bytesOut, to: counters.bytesOut)
        totalIn += deltaIn
        totalOut += deltaOut
        return Rate(bytesIn: Double(deltaIn) / elapsed, bytesOut: Double(deltaOut) / elapsed)
    }

    /// A step back that would imply more than 2 GiB between two readings is a reset
    /// (interface recreated), not a full wrap of the counter.
    private static func delta(from old: UInt32, to new: UInt32) -> UInt64 {
        let delta = new &- old
        return new < old && delta > UInt32.max / 2 ? 0 : UInt64(delta)
    }
}
