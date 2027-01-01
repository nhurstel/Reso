import AppKit
import CoreLocation

// MARK: - LocationPermissionService
// Since macOS 14, the Wi-Fi network name can only be read with location access.
// Reso never reads the location: only the permission matters to AutoSwitch.

@MainActor
final class LocationPermissionService: NSObject, ObservableObject {

    enum Status: Equatable {
        case notDetermined, authorized, denied
    }

    @Published private(set) var status: Status = .notDetermined

    /// Called when access is granted, to read the network name again.
    var onAuthorized: (() -> Void)?

    private let manager = CLLocationManager()

    override init() {
        super.init()
        status = Self.status(from: manager.authorizationStatus)
        manager.delegate = self
    }

    /// Shows the system prompt, or opens System Settings if the user has already refused.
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
