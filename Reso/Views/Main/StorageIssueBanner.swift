import SwiftUI

// MARK: - StorageIssueBanner

/// Signale un fichier de données illisible ou non enregistré. Reste affiché tant que rien n'est décidé.
struct StorageIssueBanner<Element: Codable & Sendable>: View {
    @ObservedObject var store: EncryptedStore<Element>
    /// « Profils », « Historique »…
    let title: String
    @State private var confirmsStartOver = false

    var body: some View {
        if let issue = store.storageIssue {
            NoticeBar(level: level(issue), title: headline(issue), message: detail(issue)) {
                actions(issue)
            }
            .confirmationDialog("Créer une liste vide ?", isPresented: $confirmsStartOver, titleVisibility: .visible) {
                Button("Créer une liste vide", role: .destructive) { store.startOver() }
                Button("Annuler la création", role: .cancel) {}
            } message: {
                Text("La liste sera vide. Le fichier illisible est conservé dans le même dossier.")
            }
        }
    }

    /// Critique quand des données ne peuvent plus être lues ou enregistrées.
    private func level(_ issue: StorageIssue) -> StatusLevel {
        if case .recovered = issue { return .alert }
        return .critical
    }

    private func headline(_ issue: StorageIssue) -> String {
        switch issue {
        case .unreadable:  return "\(title) : fichier illisible"
        case .recovered:   return "\(title) : copie de sauvegarde restaurée"
        case .writeFailed: return "\(title) : enregistrement impossible"
        }
    }

    private func detail(_ issue: StorageIssue) -> String {
        switch issue {
        case .unreadable(let reason):
            return "\(reason). Le fichier n’a pas été modifié. Aucun enregistrement n’est possible tant qu’il reste illisible."
        case .recovered:
            return "Le fichier principal était illisible. Vérifier la présence des dernières modifications."
        case .writeFailed(let reason):
            return "\(reason). Les modifications non enregistrées seront perdues à la fermeture de Reso."
        }
    }

    private func actions(_ issue: StorageIssue) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            switch issue {
            case .unreadable:
                Button("Relire le fichier") { store.reload() }.buttonStyle(.framed)
                Button("Créer une liste vide…") { confirmsStartOver = true }.buttonStyle(.framed)
            case .recovered:
                Button("Fermer le message") { store.dismissIssue() }.buttonStyle(.framed)
            case .writeFailed:
                Button("Enregistrer de nouveau") { store.save() }.buttonStyle(.framed)
            }
            Button("Afficher le fichier") {
                NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
            }
            .buttonStyle(.framed)
        }
    }
}
