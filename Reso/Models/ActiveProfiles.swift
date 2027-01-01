import Foundation

// MARK: - ActiveProfiles

/// Infers which profile matches the current configuration of each interface.
enum ActiveProfiles {

    /// - Parameter history: most recent first.
    static func ids(
        profiles: [NetworkProfile],
        interfaces: [NetworkInterface],
        history: [NetworkConfigSnapshot]
    ) -> Set<UUID> {
        Set(interfaces.filter(\.isActive).compactMap { interface in
            let candidates = profiles.filter { matches($0, interface) }
            let lastApplied = history.first { $0.success && $0.interfaceName == interface.bsdName }?.profileId
            if candidates.contains(where: { $0.id == lastApplied }) { return lastApplied }
            // All DHCP profiles look alike: without a trace of an application, there is no way to choose.
            return candidates.first { $0.ipMode == .staticIP }?.id
        })
    }

    private static func matches(_ profile: NetworkProfile, _ interface: NetworkInterface) -> Bool {
        guard profile.interfaceName == interface.bsdName else { return false }
        switch profile.ipMode {
        case .dhcp:
            return interface.ipv4Method == .dhcp
        case .staticIP:
            return interface.ipv4Method != .dhcp && profile.ipAddress == interface.ipv4Address
        }
    }
}
