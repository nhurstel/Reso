import SwiftUI

// MARK: - WelcomeSheet
// Présentation affichée au premier lancement.

struct WelcomeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var profileVM: ProfileViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: DashboardTheme.sectionSpacing) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Reso")
                    .font(DashboardTheme.titleFont)
                    .accessibilityAddTraits(.isHeader)
                Text("Gestion des profils réseau sur Mac")
            }

            section(
                "Profil réseau",
                "Un profil enregistre les réglages IP, DNS et proxy d’un environnement. Appliquer un profil modifie tous ces réglages.")

            section(
                "Mot de passe administrateur",
                "Selon le compte et les réglages du Mac, macOS peut le demander à chaque changement. Pour l’éviter : Réglages, Mot de passe.")

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Spacer()
                Button("Fermer", action: finish)
                    .buttonStyle(.framed)
                    .keyboardShortcut(.cancelAction)
                Button("Créer un profil") {
                    finish()
                    // La feuille doit être fermée avant d'en ouvrir une autre.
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
