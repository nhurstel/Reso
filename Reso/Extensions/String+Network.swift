import Foundation

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    var isValidIPv4: Bool { IPValidator.isValidIPv4(self) }
    var isValidIPv6: Bool { IPValidator.isValidIPv6(self) }
    var isValidIP: Bool   { isValidIPv4 || isValidIPv6 }

    var ipv4PrefixLength: Int? {
        isValidIPv4 ? IPValidator.prefixLength(from: self) : nil
    }

    /// Transforme "255.255.255.0" → "/24"
    var cidrNotation: String? {
        guard isValidIPv4 else { return nil }
        return "/\(IPValidator.prefixLength(from: self))"
    }

    /// Vérifie si c'est une adresse privée RFC1918
    var isPrivateIPv4: Bool {
        guard isValidIPv4 else { return false }
        let parts = split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return false }
        if parts[0] == 10 { return true }
        if parts[0] == 172, (16...31).contains(parts[1]) { return true }
        if parts[0] == 192, parts[1] == 168 { return true }
        return false
    }

    /// « a, b ,, c » → ["a", "b", "c"]
    var commaSeparated: [String] {
        split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// « Bureau (Été) » → « bureau-ete »
    var fileNameComponent: String {
        applyingTransform(StringTransform("Any-Latin; Latin-ASCII; Lower"), reverse: false)?
            .split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
            .joined(separator: "-") ?? ""
    }

    /// Vérifie si c'est une adresse de loopback
    var isLoopback: Bool {
        self == "127.0.0.1" || hasPrefix("127.") || self == "::1"
    }
}

extension NetworkProfile {
    var subnetDisplay: String {
        guard !subnetMask.isEmpty else { return Measure.absent }
        let prefix = IPValidator.prefixLength(from: subnetMask)
        return "\(subnetMask) (/\(prefix))"
    }
}
