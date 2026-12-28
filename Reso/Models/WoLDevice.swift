import Foundation

// MARK: - WoLDevice
// Appareil sauvegardé pour Wake-on-LAN.

struct WoLDevice: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var macAddress: String
    var ipAddress: String?
    var broadcastAddress: String
    var lastWakeAt: Date?
    var createdAt: Date = Date()

    var macDisplay: String {
        macAddress.uppercased()
    }

    var lastWakeDisplay: String {
        guard let date = lastWakeAt else { return "Aucun réveil" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
