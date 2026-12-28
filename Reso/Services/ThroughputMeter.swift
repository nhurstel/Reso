import Darwin
import Foundation

// MARK: - InterfaceCounters

/// Octets échangés par une interface depuis son activation.
/// `if_data` les expose sur 32 bits : ils repassent par zéro tous les 4 Gio.
struct InterfaceCounters: Equatable, Sendable {
    let bytesIn: UInt32
    let bytesOut: UInt32

    /// Nil si l'interface n'existe pas (adaptateur débranché, VPN fermé).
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

/// Transforme des lectures successives de compteurs en débit et en volume cumulé.
struct ThroughputMeter {

    struct Rate: Equatable {
        var bytesIn: Double
        var bytesOut: Double
        static let zero = Rate(bytesIn: 0, bytesOut: 0)
    }

    private(set) var totalIn: UInt64 = 0
    private(set) var totalOut: UInt64 = 0
    private var previous: (counters: InterfaceCounters, date: Date)?

    /// - Parameter counters: nil si l'interface a disparu ; la lecture suivante servira de référence.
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

    /// Un recul qui supposerait plus de 2 Gio entre deux lectures est une remise à zéro
    /// (interface recréée), pas un tour complet du compteur.
    private static func delta(from old: UInt32, to new: UInt32) -> UInt64 {
        let delta = new &- old
        return new < old && delta > UInt32.max / 2 ? 0 : UInt64(delta)
    }
}
