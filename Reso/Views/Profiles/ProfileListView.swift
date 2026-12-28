import SwiftUI
import AppKit

// MARK: - ProfileListView

struct ProfileListView: View {
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var profileStore: ProfileStore
    @State private var profileToDelete: NetworkProfile?
    @State private var showBatchDeleteConfirmation = false
    @State private var showExportWarning = false

    var body: some View {
        HStack(spacing: 0) {
            profileSidebar
            DashboardDivider(vertical: true)
            profileDetail
        }
        .background(DashboardTheme.background)
        .confirmationDialog(
            "Supprimer « \(profileToDelete?.name ?? "") » ?",
            isPresented: Binding(
                get: { profileToDelete != nil },
                set: { if !$0 { profileToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Supprimer", role: .destructive) {
                if let profile = profileToDelete {
                    profileVM.deleteProfile(profile)
                    profileToDelete = nil
                }
            }
            Button("Annuler", role: .cancel) {
                profileToDelete = nil
            }
        } message: {
            Text("Cette action est irréversible.")
        }
        .confirmationDialog(
            "Supprimer \(profileVM.selectedProfiles.count) profils ?",
            isPresented: $showBatchDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Supprimer \(profileVM.selectedProfiles.count) profils", role: .destructive) {
                profileVM.deleteSelectedProfiles()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Cette action est irréversible. Tous les profils sélectionnés seront supprimés.")
        }
        .alert("Exporter les profils", isPresented: $showExportWarning) {
            Button("Exporter quand même") {
                profileVM.exportAllProfiles()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Les profils seront exportés en clair (JSON). Vos données de configuration réseau (DNS, proxy, SSID) seront visibles dans le fichier.")
        }
    }

    // MARK: - Sidebar

    private var profileSidebar: some View {
        VStack(spacing: 0) {
            profileHeader
            DashboardSearchBar(text: $profileVM.searchText)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            DashboardDivider()
            profileList
        }
        .frame(width: 300)
        .background(DashboardTheme.surfaceBase)
    }

    // MARK: - Header

    private var profileHeader: some View {
        HStack {
            Text("Profils")
                .font(.title3.bold())
                .foregroundStyle(DashboardTheme.textPrimary)

            if profileVM.selectedProfiles.count > 1 {
                Text("\(profileVM.selectedProfiles.count)")
                    .font(.caption2.bold())
                    .foregroundStyle(DashboardTheme.accentText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(DashboardTheme.accentDim, in: Capsule())
            }

            Spacer()

            profileActions
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Action buttons

    private var profileActions: some View {
        HStack(spacing: 6) {
            if profileVM.selectedProfiles.count > 1 {
                Button {
                    showBatchDeleteConfirmation = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                            .font(.caption)
                        Text("\(profileVM.selectedProfiles.count)")
                            .font(.caption)
                    }
                }
                .buttonStyle(DashboardDestructiveButtonStyle())
                .help("Supprimer les \(profileVM.selectedProfiles.count) profils sélectionnés")
            }

            Button { profileVM.importProfiles() } label: {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 14, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(DashboardTheme.textSecondary)
            .frame(width: 28, height: 28)
            .background(DashboardTheme.hoverFill, in: RoundedRectangle(cornerRadius: 6))
            .help("Importer des profils depuis un fichier JSON")

            Button { showExportWarning = true } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(DashboardTheme.textSecondary)
            .frame(width: 28, height: 28)
            .background(DashboardTheme.hoverFill, in: RoundedRectangle(cornerRadius: 6))
            .help("Exporter tous les profils en fichier JSON")
            .disabled(profileStore.profiles.isEmpty)

            Button { profileVM.snapshotCurrentInterface(nil) } label: {
                Image(systemName: "camera.fill")
                    .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(DashboardTheme.textSecondary)
            .frame(width: 28, height: 28)
            .background(DashboardTheme.hoverFill, in: RoundedRectangle(cornerRadius: 6))
            .help("Capturer la configuration de l'interface active en profil")

            Button { profileVM.addProfile() } label: {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DashboardTheme.onAccent)
            }
            .buttonStyle(.plain)
            .frame(width: 28, height: 28)
            .background(DashboardTheme.accent, in: RoundedRectangle(cornerRadius: 6))
            .help("Créer un nouveau profil réseau")
        }
    }

    // MARK: - Profile list

    @ViewBuilder
    private var profileList: some View {
        if profileStore.profiles.isEmpty {
            profileEmptyState
        } else {
            profileScrollList
        }
    }

    private var profileEmptyState: some View {
        VStack {
            Spacer()
            VStack(spacing: 16) {
                Image(systemName: "rectangle.stack.badge.plus")
                    .font(.system(size: 42))
                    .foregroundStyle(DashboardTheme.textTertiary)
                    .symbolRenderingMode(.hierarchical)
                Text("Aucun profil")
                    .font(.headline)
                    .foregroundStyle(DashboardTheme.textPrimary)
                Text("Créez votre premier profil réseau pour commencer.")
                    .foregroundStyle(DashboardTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .font(.caption)
                    .frame(maxWidth: 200)
                Button("Créer un profil") { profileVM.addProfile() }
                    .buttonStyle(DashboardPrimaryButtonStyle())
            }
            Spacer()
        }
    }

    private var profileScrollList: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(profileVM.groupedProfiles) { entry in
                    SectionHeader(entry.group.isEmpty ? "Profils" : entry.group)

                    ForEach(entry.profiles) { profile in
                        ProfileRowView(profile: profile) { handleProfileTap(profile) }
                            .contextMenu { profileContextMenu(profile) }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var profileDetail: some View {
        if let profile = profileVM.selectedProfile {
            ProfileDetailView(profile: profile)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            PlaceholderView(
                title: "Sélectionner un profil",
                icon: "rectangle.stack",
                description: "Choisissez un profil ou créez-en un nouveau."
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Helpers

    private func handleProfileTap(_ profile: NetworkProfile) {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift) {
            profileVM.selectRange(to: profile)
        } else if flags.contains(.command) {
            profileVM.toggleProfileSelection(profile, extend: true)
        } else {
            profileVM.toggleProfileSelection(profile, extend: false)
        }
    }

    @ViewBuilder
    private func profileContextMenu(_ profile: NetworkProfile) -> some View {
        Button {
            profileVM.applyProfile(profile)
        } label: {
            Label("Appliquer", systemImage: "bolt.fill")
        }
        Divider()
        Button {
            profileVM.editProfile(profile)
        } label: {
            Label("Modifier", systemImage: "pencil")
        }
        Button {
            profileVM.duplicateProfile(profile)
        } label: {
            Label("Dupliquer", systemImage: "doc.on.doc")
        }
        Button {
            profileVM.toggleFavorite(profile)
        } label: {
            Label(profile.isFavorite ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: profile.isFavorite ? "heart.fill" : "heart")
        }
        Button {
            profileVM.profileStore.setDefault(profile)
        } label: {
            Label(profile.isDefault ? "Par défaut ✓" : "Définir par défaut", systemImage: "star")
        }
        Button {
            profileVM.exportProfile(profile)
        } label: {
            Label("Exporter", systemImage: "square.and.arrow.up")
        }
        Divider()
        Button(role: .destructive) {
            profileToDelete = profile
        } label: {
            Label("Supprimer", systemImage: "trash")
        }
    }
}

// MARK: - Profile row

struct ProfileRowView: View {
    let profile: NetworkProfile
    let onSelect: () -> Void
    @EnvironmentObject var profileVM: ProfileViewModel
    @State private var isHovered = false

    private var isSelected: Bool {
        profileVM.selectedProfiles.contains(profile.id)
    }

    var body: some View {
        HStack(spacing: 12) {
            // Vrai bouton : atteignable au clavier et annoncé par VoiceOver.
            Button(action: onSelect) {
                HStack(spacing: 12) {
                    profileIcon
                    profileInfo
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            applyButton
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? DashboardTheme.accentDim : (isHovered ? DashboardTheme.hoverFill : .clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? DashboardTheme.accent.opacity(0.3) : .clear, lineWidth: 0.5)
        )
        .padding(.horizontal, 8)
        .onHover { isHovered = $0 }
    }

    private var profileIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(profile.profileColor.color.opacity(0.15))
                .frame(width: 34, height: 34)
            Image(systemName: profile.icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(profile.profileColor.color)
        }
    }

    private var profileInfo: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(profile.name)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(DashboardTheme.textPrimary)
                    .lineLimit(1)
                if profileVM.activeProfileIDs.contains(profile.id) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.success)
                        .accessibilityLabel("Profil actif")
                }
                if profile.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.brandRed)
                }
                if profile.isDefault {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.brandPeach)
                }
                if profile.isAutoSwitchEnabled {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.caption2)
                        .foregroundStyle(DashboardTheme.accentText)
                }
            }
            Text("\(profile.interfaceDisplayName) · \(profile.summary)")
                .font(.caption)
                .foregroundStyle(DashboardTheme.textSecondary)
                .lineLimit(1)
        }
    }

    private var applyButton: some View {
        Button {
            profileVM.applyProfile(profile)
        } label: {
            Image(systemName: "bolt.fill")
                .font(.caption2)
                .foregroundStyle(profile.profileColor.color)
                .padding(6)
                .background(profile.profileColor.color.opacity(0.12), in: Circle())
        }
        .buttonStyle(.plain)
        .help("Appliquer ce profil")
        .accessibilityLabel("Appliquer \(profile.name)")
    }
}

// MARK: - Preview

#Preview {
    ProfileListView()
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
        .environmentObject(ProfileStore(storage: .ephemeral()))
        .frame(width: 800, height: 500)
}
