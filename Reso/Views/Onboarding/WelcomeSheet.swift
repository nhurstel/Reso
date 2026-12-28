import SwiftUI

// MARK: - WelcomeSheet
// Sheet d'onboarding affichée au premier lancement (3 pages).

struct WelcomeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var privilegeVM: PrivilegeViewModel

    @State private var currentPage = 0
    private let pageCount = 3

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if currentPage == 0 {
                    welcomePage
                        .transition(.opacity)
                        .id(0)
                }
                if currentPage == 1 {
                    privilegesPage
                        .transition(.opacity)
                        .id(1)
                }
                if currentPage == 2 {
                    profilePage
                        .transition(.opacity)
                        .id(2)
                }
            }
            .animation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85), value: currentPage)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            DashboardDivider()

            HStack {
                HStack(spacing: 8) {
                    ForEach(0..<pageCount, id: \.self) { index in
                        Circle()
                            .fill(index == currentPage ? DashboardTheme.accent : DashboardTheme.textTertiary.opacity(0.5))
                            .frame(width: index == currentPage ? 8 : 6, height: index == currentPage ? 8 : 6)
                            .shadow(color: index == currentPage ? DashboardTheme.accent.opacity(0.5) : .clear, radius: 4)
                            .animation(DashboardTheme.prefersReducedMotion ? nil : .spring(response: 0.3), value: currentPage)
                            .accessibilityHidden(true)
                    }
                }

                Spacer()

                if currentPage > 0 {
                    Button("Précédent") {
                        withAnimation(DashboardTheme.prefersReducedMotion ? nil : .default) { currentPage -= 1 }
                    }
                    .buttonStyle(DashboardSecondaryButtonStyle())
                }

                if currentPage < pageCount - 1 {
                    Button("Suivant") {
                        withAnimation(DashboardTheme.prefersReducedMotion ? nil : .default) { currentPage += 1 }
                    }
                    .buttonStyle(DashboardPrimaryButtonStyle())
                } else {
                    Button("Terminer") {
                        UserDefaults.standard.set(true, forKey: AppSettings.hasSeenOnboardingKey)
                        dismiss()
                    }
                    .buttonStyle(DashboardPrimaryButtonStyle())
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 16)
        }
        .background(DashboardTheme.background)
        .frame(width: 520, height: 440)
    }

    // MARK: - Pages

    private var welcomePage: some View {
        VStack(spacing: 24) {
            Spacer()

            ResoLogo(size: 80)
                .shadow(color: DashboardTheme.brandCorail.opacity(0.4), radius: 16, x: 0, y: 0)
                .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text("Bienvenue dans Reso")
                    .font(.largeTitle.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)

                Text("Gérez vos configurations réseau en un clic.\nProfils, DNS, proxy, IPv6 — tout est sous contrôle.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .frame(maxWidth: 380)
            }

            Spacer()
        }
        .padding()
    }

    private var privilegesPage: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                Circle()
                    .fill(DashboardTheme.warning.opacity(0.08))
                    .frame(width: 100, height: 100)
                    .accessibilityHidden(true)
                Image(systemName: "lock.shield")
                    .font(.system(size: 42))
                    .foregroundStyle(DashboardTheme.warning)
                    .symbolRenderingMode(.hierarchical)
            }

            VStack(spacing: 8) {
                Text("Privilèges administrateur")
                    .font(.title.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)

                Text("macOS demande votre mot de passe pour chaque changement réseau. L'accès rapide, facultatif, l'évite pour les adresses et les DNS, mais tout programme de votre session en profite aussi.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .frame(maxWidth: 380)
            }

            if privilegeVM.status.isActive {
                Label("Accès rapide actif", systemImage: "checkmark.shield.fill")
                    .foregroundStyle(DashboardTheme.success)
            } else {
                Button {
                    Task { await privilegeVM.install(includesProxy: false) }
                } label: {
                    Label("Activer l'accès rapide", systemImage: "lock.open")
                }
                .buttonStyle(DashboardSecondaryButtonStyle())
                .disabled(privilegeVM.isWorking)
            }

            if let message = privilegeVM.errorMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(DashboardTheme.destructive)
            }

            Text("Vous pourrez aussi le faire plus tard dans Préférences → Privilèges.")
                .font(.caption)
                .foregroundStyle(DashboardTheme.textTertiary)
                .multilineTextAlignment(.center)

            Spacer()
        }
        .padding()
    }

    private var profilePage: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                Circle()
                    .fill(DashboardTheme.success.opacity(0.08))
                    .frame(width: 100, height: 100)
                    .accessibilityHidden(true)
                Image(systemName: "rectangle.stack.badge.plus")
                    .font(.system(size: 42))
                    .foregroundStyle(DashboardTheme.success)
                    .symbolRenderingMode(.hierarchical)
            }

            VStack(spacing: 8) {
                Text("Créez votre premier profil")
                    .font(.title.bold())
                    .foregroundStyle(DashboardTheme.textPrimary)

                Text("Un profil réseau enregistre vos réglages IP, DNS et proxy. Basculez d'un environnement à l'autre instantanément.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .frame(maxWidth: 380)
            }

            Button {
                UserDefaults.standard.set(true, forKey: AppSettings.hasSeenOnboardingKey)
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    profileVM.addProfile()
                }
            } label: {
                Label("Créer un profil", systemImage: "plus")
            }
            .buttonStyle(DashboardSecondaryButtonStyle())

            Spacer()
        }
        .padding()
    }
}

// MARK: - Preview

#Preview {
    WelcomeSheet()
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
        .environmentObject(PrivilegeViewModel(quickAccess: .fixed(.notInstalled)))
}
