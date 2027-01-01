import Foundation

// MARK: - WoLDevice
// Device saved for Wake-on-LAN.

struct WoLDevice: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var macAddress: String
    var ipAddress: String?
    var broadcastAddress: String
    var lastWakeAt: Date?
    var createdAt: Date = Date()

    var macDisplay: String {
        macAddress.lowercased()
    }

    var lastWakeDisplay: String {
        lastWakeAt.map { Measure.tableDate($0) } ?? Measure.absent
    }
}
