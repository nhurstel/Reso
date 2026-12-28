import Foundation

// MARK: - WiFiState

enum WiFiState: Equatable {
    case disconnected
    case connected(String)
    /// Connecté, mais macOS masque le nom du réseau sans l'autorisation de localisation.
    case hidden

    /// Nil tant qu'aucune interface Wi-Fi n'est connue.
    /// Se base sur le lien radio : l'adresse IP disparaît brièvement quand un profil est appliqué.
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

/// Ne signale que les vrais changements de réseau : ni l'état au lancement, ni une information manquante.
struct WiFiTransitionDetector {
    private(set) var current: WiFiState?

    mutating func transition(to state: WiFiState?) -> WiFiState? {
        guard let state, state != .hidden, state != current else { return nil }
        defer { current = state }
        return current == nil ? nil : state
    }
}
