import SwiftUI

// MARK: - WelcomeSheet
// Présentation affichée au premier lancement.

struct WelcomeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var privilegeVM: PrivilegeViewModel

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

            VStack(alignment: .leading, spacing: DashboardTheme.titleSpacing) {
                section(
                    "Mot de passe administrateur",
                    "macOS le demande à chaque changement de réglage réseau. Une autorisation permanente, facultative, l’évite pour les adresses et les DNS.")
                Text("Attention : elle vaut aussi pour toutes les autres apps de ce compte. Une app malveillante pourrait changer les DNS sans prévenir.")
                    .fixedSize(horizontal: false, vertical: true)
                quickAccess
            }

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
        .frame(width: 500, height: 430)
        .appSurface()
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionTitle(title)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var quickAccess: some View {
        if privilegeVM.status.isActive {
            StatusLabel(.normal, "Mot de passe non demandé")
        } else {
            ActionButton("Ne plus demander le mot de passe", isBusy: privilegeVM.isWorking) {
                Task { await privilegeVM.install(includesProxy: false) }
            }
            .buttonStyle(.framed)
            if let message = privilegeVM.errorMessage { ErrorText(message) }
            Text("Modifiable à tout moment : Réglages, Accès administrateur.").caption()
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
        .environmentObject(PrivilegeViewModel(quickAccess: .fixed(.notInstalled)))
}
