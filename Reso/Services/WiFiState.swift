import Foundation

// MARK: - WiFiState

enum WiFiState: Equatable {
    case disconnected
    case connected(String)
    /// Connected, but macOS hides the network name without location access.
    case hidden

    /// Nil as long as no Wi-Fi interface is known.
    /// Based on the radio link: the IP address disappears briefly when a profile is applied.
    init?(interfaces: [NetworkInterface]) {
        guard let wifi = interfaces.first(where: { $0.type == .wifi }) else { return nil }
        if let ssid = wifi.ssid, !ssid.isEmpty {
            self = .connected(ssid)
        } else {
            self = wifi.isLinkActive ? .hidden : .disconnected
        }
    }
}

// MARK: - WiFiTransitionDetector

/// Reports each network joined or left, and ignores missing information. The network found at launch
/// counts as joined: otherwise, the result would depend on which comes first, Reso or the connection.
struct WiFiTransitionDetector {
    private(set) var current: WiFiState?

    mutating func transition(to state: WiFiState?) -> WiFiState? {
        guard let state, state != .hidden, state != current else { return nil }
        defer { current = state }
        return current == nil && state == .disconnected ? nil : state
    }
}
