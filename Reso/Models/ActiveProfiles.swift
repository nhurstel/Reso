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
            // Unknown settings: no state rather than a wrong one.
            guard let current = interface.configuration?.normalized else { return nil }
            let candidates = profiles.filter {
                $0.interfaceName == interface.bsdName && $0.configuration.normalized == current
            }
            let lastApplied = history.first { $0.success && $0.interfaceName == interface.bsdName }?.profileId
            if candidates.contains(where: { $0.id == lastApplied }) { return lastApplied }
            // DHCP profiles often look alike: without a trace of an application, there is no way to choose.
            return candidates.first { $0.ipMode == .staticIP }?.id
        })
    }
}
