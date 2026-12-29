import Foundation
import AppKit
import UniformTypeIdentifiers

// MARK: - ProfileImportExport
// Gère l'import/export de profils via NSSavePanel/NSOpenPanel.
// Les fichiers exportés sont en JSON non chiffré pour la portabilité entre machines.

/// Wrapper pour les fichiers d'export — inclut des métadonnées.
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

/// Lecture d'un fichier reçu : il peut venir de n'importe qui.
enum ProfileImport {

    struct Rejected: Equatable {
        let name: String
        let reason: String
    }

    struct Preview {
        let profiles: [NetworkProfile]
        let rejected: [Rejected]
    }

    /// Profils prêts à être ajoutés, et profils refusés avec la raison.
    /// - Parameter localNames: nom affiché de chaque interface de ce Mac, par nom BSD. Celui du
    ///   fichier n'est jamais repris : il peut désigner une autre interface que celle modifiée.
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

    /// « http://site-connu@autre.test/ » contacte autre.test : trompeur à la relecture.
    /// Cherché dans le texte brut : `URLComponents.user` est nil si l'identifiant est mal encodé (`%FF@`).
    private static func misleadingPAC(_ proxy: ProxyConfig) -> String? {
        guard proxy.isEnabled, proxy.hasPAC, let scheme = proxy.pacURL.range(of: "://") else { return nil }
        let server = proxy.pacURL[scheme.upperBound...].prefix { !"/?#".contains($0) }
        guard server.contains("@") else { return nil }
        return "URL PAC avec identifiant : le serveur réel peut être masqué. Retirer l’identifiant de l’adresse."
    }

    /// Accepte le format d'export (avec métadonnées) ou un simple tableau de profils.
    static func decode(_ data: Data) throws -> [NetworkProfile] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let wrapper = try? decoder.decode(ProfileExportWrapper.self, from: data) { return wrapper.profiles }
        return try decoder.decode([NetworkProfile].self, from: data)
    }

    /// Tout ce qui décide du chemin du trafic, à montrer avant l'import.
    static func details(of profile: NetworkProfile) -> [String] {
        let isKnown = profile.interfaceDisplayName != profile.interfaceName
        let interface = isKnown
            ? "\(profile.interfaceDisplayName) (\(profile.interfaceName))" : "\(profile.interfaceName), absente de ce Mac"
        var lines = ["\(interface) · \(profile.summary)"]
        if profile.ipMode == .staticIP { lines.append("Masque : \(profile.subnetMask)") }
        if profile.ipMode == .staticIP, !profile.gateway.isEmpty { lines.append("Passerelle : \(profile.gateway)") }
        if profile.ipv6Mode == .disabled { lines.append("IPv6 : désactivé") }
        if profile.ipv6Mode == .manual { lines.append("IPv6 : \(profile.ipv6Address)/\(profile.ipv6PrefixLength)") }
        lines.append("DNS : \(profile.dnsServers.isEmpty ? "automatique" : profile.dnsDisplay)")
        if !profile.searchDomains.isEmpty {
            lines.append("Domaines de recherche : \(profile.searchDomains.joined(separator: ", "))")
        }
        let proxy = profile.proxy
        guard proxy.isEnabled else { return lines }
        if proxy.hasHTTP { lines.append("Proxy HTTP : \(proxy.httpHost):\(proxy.httpPort)") }
        if proxy.hasHTTPS { lines.append("Proxy HTTPS : \(proxy.effectiveHTTPSHost):\(proxy.effectiveHTTPSPort)") }
        if proxy.hasSOCKS { lines.append("Proxy SOCKS : \(proxy.socksHost):\(proxy.socksPort)") }
        if proxy.hasPAC { lines.append("Proxy automatique (URL PAC) : \(proxy.pacURL)") }
        if proxy.hasBypass { lines.append("Contournement du proxy : \(proxy.bypassList.joined(separator: ", "))") }
        return lines
    }

    /// Un nom ne doit pas pouvoir imiter une autre ligne ni inverser le sens du texte affiché.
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

    /// Nouvel identifiant, et rien qui puisse s'appliquer sans action de l'utilisateur.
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

    /// Nom proposé : minuscules sans accent, mots séparés par un tiret.
    /// `2026-12-29-reso-profils.resoprofile`, ou `reso-bureau-client.resoprofile` pour un seul profil.
    static func fileName(for profiles: [NetworkProfile], date: Date = Date()) -> String {
        let single = profiles.count == 1 ? profiles.first?.name.fileNameComponent : nil
        let name = single.flatMap { $0.isEmpty ? nil : "reso-\($0)" } ?? "\(Measure.fileDate(date))-reso-profils"
        return "\(name).\(fileExtension)"
    }

    /// Exporte un ou plusieurs profils vers un fichier .resoprofile.
    /// - Parameter profiles: Les profils à exporter.
    /// - Returns: `false` si l'utilisateur a annulé.
    static func exportProfiles(_ profiles: [NetworkProfile]) throws -> Bool {
        let panel = NSSavePanel()
        panel.title = "Exporter les profils"
        panel.nameFieldLabel = "Nom du fichier"
        panel.message = "Le fichier n’est pas chiffré. Les adresses, les proxys et les noms de réseau Wi-Fi y sont lisibles."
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
        ResoLogger.profiles.info("Export : \(profiles.count) profil(s) → \(url.lastPathComponent)")
        return true
    }

    // MARK: - Import

    /// Contenu du fichier choisi, ou nil si l'utilisateur a annulé.
    static func chooseFile() throws -> Data? {
        let panel = NSOpenPanel()
        panel.title = "Importer des profils"
        panel.message = "Formats acceptés : .resoprofile et .json"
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
