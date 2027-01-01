import SwiftUI

// MARK: - WelcomeSheet
// Introduction shown at the first launch.

struct WelcomeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var profileVM: ProfileViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Reso")
                    .font(DashboardTheme.titleFont)
                    .accessibilityAddTraits(.isHeader)
                Text("Network profiles for Mac")
            }

            section(
                String(localized: "Network profile"),
                String(localized: "A profile stores the IP, DNS and proxy settings of an environment. Applying a profile changes all of these settings."))

            section(
                String(localized: "Administrator password"),
                String(localized: "Depending on the account and the Mac’s settings, macOS may ask for it at each change. To avoid this: Settings, Password."))

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Spacer()
                Button("Close", action: finish)
                    .buttonStyle(.framed)
                    .keyboardShortcut(.cancelAction)
                Button("New Profile") {
                    finish()
                    // The sheet must be closed before another one opens.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        profileVM.addProfile()
                    }
                }
                .buttonStyle(.prominent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(DashboardTheme.margin)
        .frame(width: 500, height: 320)
        .appSurface()
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionTitle(title)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: AppSettings.hasSeenOnboardingKey)
        dismiss()
    }
}

// MARK: - Preview

#Preview {
    WelcomeSheet()
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
}
