import Foundation

// MARK: - AddressSettings
// Address, subnet mask and gateway edited directly in the Interfaces screen.

struct AddressSettings: Equatable, Sendable {
    var address: String
    var mask: String
    var gateway: String

    init(address: String = "", mask: String = "255.255.255.0", gateway: String = "") {
        self.address = address
        self.mask = mask
        self.gateway = gateway
    }

    /// Current values of the interface.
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
    // Under the fields: an empty entry is not "wrong", but it prevents applying.

    var addressError: String? {
        address.trimmed.isEmpty || IPValidator.isValidIPv4(address.trimmed)
            ? nil : String(localized: "Invalid IP address. Enter four values from 0 to 255.")
    }

    var maskError: String? {
        mask.trimmed.isEmpty || IPValidator.isValidSubnetMask(mask.trimmed)
            ? nil : String(localized: "Invalid subnet mask. Example: 255.255.255.0.")
    }

    var gatewayError: String? {
        gateway.trimmed.isEmpty || IPValidator.isValidIPv4(gateway.trimmed)
            ? nil : String(localized: "Invalid gateway. Enter four values from 0 to 255.")
    }

    /// Same rules as for a profile.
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

    /// Common when the address moves to another network and the old gateway is left in place.
    /// Allowed by macOS: reported, not refused.
    var isGatewayOutsideSubnet: Bool {
        let values = trimmed
        return isValid && !values.gateway.isEmpty
            && !IPValidator.isInSameSubnet(values.address, values.gateway, mask: values.mask)
    }
}

extension NetworkInterface {
    /// The address of a VPN is given by its server. Without a saved setting, there is nothing to edit.
    var canEditAddress: Bool {
        ipv4Method != nil && type != .vpn && type != .loopback
    }
}
