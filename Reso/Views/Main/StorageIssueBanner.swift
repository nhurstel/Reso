import SwiftUI

// MARK: - StorageIssueBanner

/// Reports a data file that is unreadable or not saved. Stays visible until a decision is made.
struct StorageIssueBanner<Element: Codable & Sendable>: View {
    @ObservedObject var store: EncryptedStore<Element>
    /// "Profiles", "History"…
    let title: String
    @State private var confirmsStartOver = false

    var body: some View {
        if let issue = store.storageIssue {
            NoticeBar(level: level(issue), title: headline(issue), message: detail(issue)) {
                actions(issue)
            }
            .confirmationDialog("Create an empty list?", isPresented: $confirmsStartOver, titleVisibility: .visible) {
                Button("Create Empty List", role: .destructive) { store.startOver() }
                Button("Cancel Creation", role: .cancel) {}
            } message: {
                Text("The list will be empty. The unreadable file is kept in the same folder.")
            }
        }
    }

    /// Critical when data can no longer be read or saved.
    private func level(_ issue: StorageIssue) -> StatusLevel {
        if case .recovered = issue { return .alert }
        return .critical
    }

    private func headline(_ issue: StorageIssue) -> String {
        switch issue {
        case .unreadable:  return String(localized: "\(title): unreadable file")
        case .recovered:   return String(localized: "\(title): backup copy restored")
        case .writeFailed: return String(localized: "\(title): could not save")
        }
    }

    private func detail(_ issue: StorageIssue) -> String {
        switch issue {
        case .unreadable(let reason):
            return String(localized: "\(reason). The file has not been changed. Nothing can be saved while it remains unreadable.")
        case .recovered:
            return String(localized: "The main file was unreadable. Check that the latest changes are present.")
        case .writeFailed(let reason):
            return String(localized: "\(reason). Unsaved changes will be lost when Reso quits.")
        }
    }

    private func actions(_ issue: StorageIssue) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            switch issue {
            case .unreadable:
                Button("Read File Again") { store.reload() }.buttonStyle(.framed)
                Button("Create Empty List…") { confirmsStartOver = true }.buttonStyle(.framed)
            case .recovered:
                Button("Dismiss") { store.dismissIssue() }.buttonStyle(.framed)
            case .writeFailed:
                Button("Save Again") { store.save() }.buttonStyle(.framed)
            }
            Button("Show File") {
                NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
            }
            .buttonStyle(.framed)
        }
    }
}
