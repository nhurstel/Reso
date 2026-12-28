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
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.title3)
                    .foregroundStyle(DashboardTheme.warning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline(issue))
                        .font(.callout.bold())
                        .foregroundStyle(DashboardTheme.textPrimary)
                    Text(detail(issue))
                        .font(.caption)
                        .foregroundStyle(DashboardTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    actions(issue)
                }
                Spacer(minLength: 0)
            }
            .glassCard(padding: 12)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .confirmationDialog("Créer une liste vide ?", isPresented: $confirmsStartOver) {
                Button("Créer une liste vide", role: .destructive) { store.startOver() }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Le fichier illisible est conservé dans le même dossier.")
            }
        }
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
            return "\(reason). Le fichier n’a pas été modifié. Aucun enregistrement n’est possible tant que le problème persiste."
        case .recovered:
            return "Le fichier principal était illisible. Vérifier la présence des dernières modifications."
        case .writeFailed(let reason):
            return "\(reason). Les modifications non enregistrées seront perdues à la fermeture de Reso."
        }
    }

    @ViewBuilder
    private func actions(_ issue: StorageIssue) -> some View {
        HStack(spacing: 8) {
            switch issue {
            case .unreadable:
                Button("Réessayer") { store.reload() }
                    .buttonStyle(DashboardPrimaryButtonStyle())
                showInFinder
                Button("Créer une liste vide…") { confirmsStartOver = true }
                    .buttonStyle(DashboardSecondaryButtonStyle())
            case .recovered:
                Button("Fermer") { store.dismissIssue() }
                    .buttonStyle(DashboardPrimaryButtonStyle())
                showInFinder
            case .writeFailed:
                Button("Réessayer") { store.save() }
                    .buttonStyle(DashboardPrimaryButtonStyle())
                showInFinder
            }
        }
        .padding(.top, 4)
    }

    private var showInFinder: some View {
        Button("Afficher dans le Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
        }
        .buttonStyle(DashboardSecondaryButtonStyle())
    }
}
