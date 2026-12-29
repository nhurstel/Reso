import Foundation

// MARK: - AddressSettings
// Adresse, masque et passerelle modifiés directement dans l'écran Interfaces.

struct AddressSettings: Equatable, Sendable {
    var address: String
    var mask: String
    var gateway: String

    init(address: String = "", mask: String = "255.255.255.0", gateway: String = "") {
        self.address = address
        self.mask = mask
        self.gateway = gateway
    }

    /// Valeurs en cours de l'interface.
    init(_ interface: NetworkInterface) {
        self.init(
            address: interface.ipv4Address ?? "",
            mask: interface.subnetMask ?? "255.255.255.0",
            gateway: interface.gateway ?? "")
    }

    var trimmed: AddressSettings {
        AddressSettings(address: address.trimmed, mask: mask.trimmed, gateway: gateway.trimmed)
    }

    // MARK: - Validation
    // Sous les champs : une saisie vide n'est pas « fausse », mais elle bloque l'application.

    var addressError: String? {
        address.trimmed.isEmpty || IPValidator.isValidIPv4(address.trimmed)
            ? nil : "Adresse IP invalide. Saisir quatre valeurs de 0 à 255."
    }

    var maskError: String? {
        mask.trimmed.isEmpty || IPValidator.isValidSubnetMask(mask.trimmed)
            ? nil : "Masque invalide. Exemple : 255.255.255.0."
    }

    var gatewayError: String? {
        gateway.trimmed.isEmpty || IPValidator.isValidIPv4(gateway.trimmed)
            ? nil : "Passerelle invalide. Saisir quatre valeurs de 0 à 255."
    }

    /// Mêmes règles que pour un profil.
    var problems: [String] {
        let values = trimmed
        var profile = NetworkProfile(name: "", interfaceName: "", interfaceDisplayName: "")
        profile.ipMode = .staticIP
        profile.ipAddress = values.address
        profile.subnetMask = values.mask
        profile.gateway = values.gateway
        return ProfileValidator.problems(in: profile)
    }

    var isValid: Bool { problems.isEmpty }

    /// Fréquent quand l'adresse change de réseau et que l'ancienne passerelle est restée.
    /// Permis par macOS : signalé, pas refusé.
    var isGatewayOutsideSubnet: Bool {
        let values = trimmed
        return isValid && !values.gateway.isEmpty
            && !IPValidator.isInSameSubnet(values.address, values.gateway, mask: values.mask)
    }
}

extension NetworkInterface {
    /// L'adresse d'un VPN est donnée par son serveur. Sans réglage enregistré, il n'y a rien à modifier.
    var canEditAddress: Bool {
        ipv4Method != nil && type != .vpn && type != .loopback
    }
}
