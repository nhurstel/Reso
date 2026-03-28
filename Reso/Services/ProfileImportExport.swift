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

@MainActor
enum ProfileImportExport {

    static let fileExtension = "resoprofile"

    // MARK: - Export

    /// Exporte un ou plusieurs profils vers un fichier .resoprofile.
    /// - Parameter profiles: Les profils à exporter.
    /// - Returns: `true` si l'export a réussi.
    @discardableResult
    static func exportProfiles(_ profiles: [NetworkProfile]) -> Bool {
        let panel = NSSavePanel()
        panel.title = "Exporter les profils"
        panel.nameFieldLabel = "Nom du fichier :"
        panel.canCreateDirectories = true

        // Nom par défaut basé sur le contenu
        if profiles.count == 1, let first = profiles.first {
            panel.nameFieldStringValue = "\(first.name).\(fileExtension)"
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            panel.nameFieldStringValue = "Reso-Profils-\(formatter.string(from: Date())).\(fileExtension)"
        }

        if let utType = UTType(filenameExtension: fileExtension) {
            panel.allowedContentTypes = [utType]
        } else {
            panel.allowedContentTypes = [.json]
        }

        guard panel.runModal() == .OK, let url = panel.url else {
            return false
        }

        do {
            let wrapper = ProfileExportWrapper(profiles: profiles)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(wrapper)
            try data.write(to: url, options: .atomic)

            ResoLogger.profiles.info("Export : \(profiles.count) profil(s) → \(url.lastPathComponent)")
            return true
        } catch {
            ResoLogger.profiles.error("Export échoué : \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Import

    /// Importe des profils depuis un fichier .resoprofile ou .json.
    /// Les profils importés reçoivent de nouveaux UUIDs pour éviter les conflits.
    /// - Returns: Les profils importés, ou nil si l'utilisateur a annulé.
    static func importProfiles() -> [NetworkProfile]? {
        let panel = NSOpenPanel()
        panel.title = "Importer des profils"
        panel.message = "Sélectionnez un fichier .resoprofile ou .json"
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

        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            var profiles: [NetworkProfile]

            // Essayer d'abord le format wrapper (avec métadonnées)
            if let wrapper = try? decoder.decode(ProfileExportWrapper.self, from: data) {
                profiles = wrapper.profiles
                ResoLogger.profiles.info("Import wrapper v\(wrapper.version) : \(profiles.count) profil(s) depuis \(url.lastPathComponent)")
            } else {
                // Fallback sur un tableau brut de profils
                profiles = try decoder.decode([NetworkProfile].self, from: data)
                ResoLogger.profiles.info("Import brut : \(profiles.count) profil(s) depuis \(url.lastPathComponent)")
            }

            // Assigner de nouveaux UUIDs pour éviter les conflits
            let now = Date()
            profiles = profiles.map { original in
                var p = original
                p.id = UUID()
                p.createdAt = now
                p.updatedAt = now
                return p
            }

            return profiles
        } catch {
            ResoLogger.profiles.error("Import échoué : \(error.localizedDescription)")
            return nil
        }
    }
}
