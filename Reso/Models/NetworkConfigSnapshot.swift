import Foundation

// MARK: - NetworkConfigSnapshot
// Records a network configuration event (success or failure).

struct NetworkConfigSnapshot: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let profileId: UUID
    let profileName: String
    let profileColor: String          // ProfileColor.rawValue, e.g. "blue"
    let interfaceName: String
    let interfaceDisplayName: String
    let ipMode: NetworkProfile.IPMode
    let ipAddress: String
    let subnetMask: String
    let gateway: String
    let dnsServers: [String]
    let success: Bool
    let errorMessage: String?

    /// Creates a snapshot from an applied profile.
    init(profile: NetworkProfile, success: Bool, errorMessage: String? = nil) {
        self.id = UUID()
        self.timestamp = Date()
        self.profileId = profile.id
        self.profileName = profile.name
        self.profileColor = profile.color
        self.interfaceName = profile.interfaceName
        self.interfaceDisplayName = profile.interfaceDisplayName
        self.ipMode = profile.ipMode
        self.ipAddress = profile.ipAddress
        self.subnetMask = profile.subnetMask
        self.gateway = profile.gateway
        self.dnsServers = profile.dnsServers
        self.success = success
        self.errorMessage = errorMessage
    }

    // MARK: - Codable
    // The encoder is synthesized by the Swift compiler.
    // The decoder is custom, to migrate earlier versions
    // (e.g. profileColor missing in snapshots created before 2026-03-22).
    // Do not add a custom encoder without need: it would complicate future migrations.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        timestamp = try c.decode(Date.self, forKey: .timestamp)
        profileId = try c.decode(UUID.self, forKey: .profileId)
        profileName = try c.decode(String.self, forKey: .profileName)
        profileColor = try c.decodeIfPresent(String.self, forKey: .profileColor) ?? "blue"
        interfaceName = try c.decode(String.self, forKey: .interfaceName)
        interfaceDisplayName = try c.decode(String.self, forKey: .interfaceDisplayName)
        ipMode = try c.decode(NetworkProfile.IPMode.self, forKey: .ipMode)
        ipAddress = try c.decode(String.self, forKey: .ipAddress)
        subnetMask = try c.decode(String.self, forKey: .subnetMask)
        gateway = try c.decode(String.self, forKey: .gateway)
        dnsServers = try c.decode([String].self, forKey: .dnsServers)
        success = try c.decode(Bool.self, forKey: .success)
        errorMessage = try c.decodeIfPresent(String.self, forKey: .errorMessage)
    }
}
