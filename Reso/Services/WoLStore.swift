import Foundation

// MARK: - WoLStore
// Appareils Wake-on-LAN enregistrés, persistés chiffrés dans wol_devices.resodb.

@MainActor
final class WoLStore: EncryptedStore<WoLDevice> {

    var devices: [WoLDevice] { items }

    init(storage: StorageLocation) {
        super.init(name: "wol_devices", storage: storage)
    }

    // MARK: - CRUD

    /// Une adresse MAC n'est enregistrée qu'une fois.
    func add(_ device: WoLDevice) {
        guard !devices.contains(where: { $0.macAddress.lowercased() == device.macAddress.lowercased() }) else { return }
        mutate { $0.append(device) }
        ResoLogger.scanner.info("WoL — appareil enregistré : \(device.name) (\(device.macAddress))")
    }

    func delete(_ device: WoLDevice) {
        guard devices.contains(where: { $0.id == device.id }) else { return }
        mutate { $0.removeAll { $0.id == device.id } }
    }

    func recordWake(_ device: WoLDevice) {
        edit(device) { $0.lastWakeAt = Date() }
    }

    func updateName(_ device: WoLDevice, name: String) {
        edit(device) { $0.name = name }
    }

    private func edit(_ device: WoLDevice, _ change: (inout WoLDevice) -> Void) {
        guard let index = devices.firstIndex(where: { $0.id == device.id }) else { return }
        mutate { change(&$0[index]) }
    }
}
