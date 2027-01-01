import Foundation
import AppKit
import UniformTypeIdentifiers

// MARK: - ProfileImportExport
// Imports and exports profiles with NSSavePanel/NSOpenPanel.
// Exported files are unencrypted JSON, to be portable between Macs.

/// Wrapper for export files, with metadata.
struct ProfileExportWrapper: Codable {
    let version: String
    let exportDate: Date
    let appVersion: String
    let profiles: [NetworkProfile]

    init(profiles: [NetworkProfile]) {
        self.version = "1.0"
        self.exportDate = Date()
        self.appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        self.profiles = profiles
    }
}

// MARK: - ProfileImport

/// Reading of a received file: it can come from anyone.
enum ProfileImport {

    struct Rejected: Equatable {
        let name: String
        let reason: String
    }

    struct Preview {
        let profiles: [NetworkProfile]
        let rejected: [Rejected]
    }

    /// Profiles ready to be added, and refused profiles with the reason.
    /// - Parameter localNames: displayed name of each interface of this Mac, by BSD name. The one
    ///   from the file is never used: it may name another interface than the one changed.
    static func read(_ data: Data, localNames: [String: String] = [:]) throws -> Preview {
        var profiles: [NetworkProfile] = []
        var rejected: [Rejected] = []
        for var profile in try decode(data).map(cleaned) {
            profile.interfaceDisplayName = localNames[profile.interfaceName] ?? profile.interfaceName
            if let problem = ProfileValidator.problems(in: profile).first ?? misleadingPAC(profile.proxy) {
                rejected.append(Rejected(name: profile.name, reason: withoutControls(problem)))
            } else {
                profiles.append(neutralized(profile))
            }
        }
        return Preview(profiles: profiles, rejected: rejected)
    }

    /// "http://known-site@other.test/" contacts other.test: misleading when reviewed.
    /// Searched in the raw text: `URLComponents.user` is nil if the user name is badly encoded (`%FF@`).
    private static func misleadingPAC(_ proxy: ProxyConfig) -> String? {
        guard proxy.isEnabled, proxy.hasPAC, let scheme = proxy.pacURL.range(of: "://") else { return nil }
        let server = proxy.pacURL[scheme.upperBound...].prefix { !"/?#".contains($0) }
        guard server.contains("@") else { return nil }
        return String(localized: "PAC URL with credentials: the real server may be hidden. Remove the credentials from the address.")
    }

    /// Accepts the export format (with metadata) or a plain array of profiles.
    static func decode(_ data: Data) throws -> [NetworkProfile] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let wrapper = try? decoder.decode(ProfileExportWrapper.self, from: data) { return wrapper.profiles }
        return try decoder.decode([NetworkProfile].self, from: data)
    }

    /// Everything that determines the path of the traffic, to show before the import.
    static func details(of profile: NetworkProfile) -> [String] {
        let isKnown = profile.interfaceDisplayName != profile.interfaceName
        let interface = isKnown
            ? "\(profile.interfaceDisplayName) (\(profile.interfaceName))" : String(localized: "\(profile.interfaceName), not on this Mac")
        var lines = ["\(interface) · \(profile.summary)"]
        if profile.ipMode == .staticIP { lines.append(String(localized: "Subnet mask: \(profile.subnetMask)")) }
        if profile.ipMode == .staticIP, !profile.gateway.isEmpty { lines.append(String(localized: "Gateway: \(profile.gateway)")) }
        if profile.ipv6Mode == .disabled { lines.append(String(localized: "IPv6: off")) }
        if profile.ipv6Mode == .manual { lines.append(String(localized: "IPv6: \(profile.ipv6Address)/\(profile.ipv6PrefixLength)")) }
        if profile.ipv6Mode == .manual, !profile.ipv6Gateway.isEmpty {
            lines.append(String(localized: "IPv6 gateway: \(profile.ipv6Gateway)"))
        }
        lines.append(String(localized: "DNS: \(profile.dnsServers.isEmpty ? String(localized: "automatic") : profile.dnsDisplay)"))
        if !profile.searchDomains.isEmpty {
            lines.append(String(localized: "Search domains: \(profile.searchDomains.joined(separator: ", "))"))
        }
        let proxy = profile.proxy
        guard proxy.isEnabled else { return lines }
        if proxy.hasHTTP { lines.append(String(localized: "HTTP proxy: \(proxy.httpHost):\(proxy.httpPort)")) }
        if proxy.hasHTTPS { lines.append(String(localized: "HTTPS proxy: \(proxy.effectiveHTTPSHost):\(proxy.effectiveHTTPSPort)")) }
        if proxy.hasSOCKS { lines.append(String(localized: "SOCKS proxy: \(proxy.socksHost):\(proxy.socksPort)")) }
        if proxy.hasPAC { lines.append(String(localized: "Automatic proxy (PAC URL): \(proxy.pacURL)")) }
        if proxy.hasBypass { lines.append(String(localized: "Proxy bypass: \(proxy.bypassList.joined(separator: ", "))")) }
        return lines
    }

    /// A name must not be able to imitate another line or reverse the direction of the text.
    private static func cleaned(_ profile: NetworkProfile) -> NetworkProfile {
        var copy = profile
        copy.name = withoutControls(profile.name)
        copy.groupName = withoutControls(profile.groupName)
        copy.interfaceName = withoutControls(profile.interfaceName)
        return copy
    }

    private static func withoutControls(_ text: String) -> String {
        let forbidden = CharacterSet.controlCharacters.union(.newlines)
        return String(String.UnicodeScalarView(text.unicodeScalars.filter { !forbidden.contains($0) }))
    }

    /// New identifier, and nothing that could apply without an action of the user.
    static func neutralized(_ profile: NetworkProfile) -> NetworkProfile {
        var copy = profile
        copy.id = UUID()
        copy.createdAt = Date()
        copy.updatedAt = copy.createdAt
        copy.isAutoSwitchEnabled = false
        return copy
    }
}

// MARK: - ProfileImportExport

@MainActor
enum ProfileImportExport {

    static let fileExtension = "resoprofile"

    // MARK: - Export

    /// Suggested name: lowercase without accents, words separated by a hyphen.
    /// `2026-12-29-reso-profiles.resoprofile`, or `reso-office.resoprofile` for a single profile.
    static func fileName(for profiles: [NetworkProfile], date: Date = Date()) -> String {
        let single = profiles.count == 1 ? profiles.first?.name.fileNameComponent : nil
        let name = single.flatMap { $0.isEmpty ? nil : "reso-\($0)" } ?? "\(Measure.fileDate(date))-reso-profiles"
        return "\(name).\(fileExtension)"
    }

    /// Exports one or more profiles to a .resoprofile file.
    /// - Parameter profiles: The profiles to export.
    /// - Returns: `false` if the user cancelled.
    static func exportProfiles(_ profiles: [NetworkProfile]) throws -> Bool {
        let panel = NSSavePanel()
        panel.title = String(localized: "Export Profiles")
        panel.nameFieldLabel = String(localized: "File name")
        panel.message = String(localized: "The file is not encrypted. Addresses, proxies and Wi-Fi network names are readable.")
        panel.canCreateDirectories = true

        panel.nameFieldStringValue = fileName(for: profiles)

        if let utType = UTType(filenameExtension: fileExtension) {
            panel.allowedContentTypes = [utType]
        } else {
            panel.allowedContentTypes = [.json]
        }

        guard panel.runModal() == .OK, let url = panel.url else {
            return false
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(ProfileExportWrapper(profiles: profiles)).write(to: url, options: .atomic)
        ResoLogger.profiles.info("Export: \(profiles.count) profile(s) → \(url.lastPathComponent)")
        return true
    }

    // MARK: - Import

    /// Content of the selected file, or nil if the user cancelled.
    static func chooseFile() throws -> Data? {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Profiles")
        panel.message = String(localized: "Supported formats: .resoprofile and .json")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        var types: [UTType] = [.json]
        if let utType = UTType(filenameExtension: fileExtension) {
            types.insert(utType, at: 0)
        }
        panel.allowedContentTypes = types

        guard panel.runModal() == .OK, let url = panel.url else {
            return nil
        }

        return try Data(contentsOf: url)
    }
}
