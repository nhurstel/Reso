import AppKit
import CoreLocation

// MARK: - LocationPermissionService
// Depuis macOS 14, le nom du réseau Wi-Fi n'est lisible qu'avec l'autorisation de localisation.
// Reso ne lit jamais la position : seule l'autorisation compte pour AutoSwitch.

@MainActor
final class LocationPermissionService: NSObject, ObservableObject {

    enum Status: Equatable {
        case notDetermined, authorized, denied
    }

    @Published private(set) var status: Status = .notDetermined

    /// Appelé quand l'autorisation est accordée, pour relire le nom du réseau.
    var onAuthorized: (() -> Void)?

    private let manager = CLLocationManager()

    override init() {
        super.init()
        status = Self.status(from: manager.authorizationStatus)
        manager.delegate = self
    }

    /// Affiche la demande système, ou ouvre les Réglages si l'utilisateur a déjà refusé.
    func request() {
        switch status {
        case .authorized:
            break
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    nonisolated static func status(from status: CLAuthorizationStatus) -> Status {
        switch status {
        case .notDetermined:       return .notDetermined
        case .restricted, .denied: return .denied
        default:                   return .authorized
        }
    }
}

// MARK: - CLLocationManagerDelegate

extension LocationPermissionService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let new = Self.status(from: manager.authorizationStatus)
        Task { @MainActor in
            guard new != status else { return }
            status = new
            if new == .authorized { onAuthorized?() }
        }
    }
}
