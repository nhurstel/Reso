import SwiftUI

// MARK: - GroupEditorView
// Création et modification d'un groupe : son nom et, si besoin, les profils qu'il contient.

struct GroupEditorView: View {
    @State var draft: ProfileViewModel.GroupDraft
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var profileStore: ProfileStore

    private var isNew: Bool { draft.original == nil }
    private var canSave: Bool { draft.isValid(existing: profileStore.groupNames) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(isNew ? "Nouveau groupe" : "Modifier le groupe")
            Rule()
            TextInput(
                label: "Nom", text: $draft.name, example: "Tournée",
                error: draft.nameError(existing: profileStore.groupNames), autofocus: true, onSubmit: save)
            .padding(DashboardTheme.margin)
            Text("Profils, facultatif : \(draft.members.count) sur \(profileStore.profiles.count)")
                .bold()
                .padding(.horizontal, DashboardTheme.margin)
                .padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(profileStore.profiles, content: row)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DashboardTheme.margin)
                .padding(.vertical, 8)
            }
            Rule()
            footer
        }
        .frame(width: 420, height: 460)
        .appSurface()
    }

    private func row(_ profile: NetworkProfile) -> some View {
        Toggle(isOn: Binding(
            get: { draft.members.contains(profile.id) },
            set: { if $0 { draft.members.insert(profile.id) } else { draft.members.remove(profile.id) } })
        ) {
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                if !profile.groupName.isEmpty, profile.groupName != draft.original {
                    Text("Actuellement dans « \(profile.groupName) »").caption()
                }
            }
            .lineLimit(1)
        }
        .toggleStyle(.square)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Spacer()
            Button("Annuler") { profileVM.groupDraft = nil }
                .buttonStyle(.framed)
                .keyboardShortcut(.cancelAction)
            Button(isNew ? "Créer le groupe" : "Enregistrer le groupe", action: save)
                .buttonStyle(.prominent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSave)
        }
        .padding(.horizontal, DashboardTheme.margin)
        .padding(.vertical, 12)
    }

    private func save() {
        if canSave { profileVM.saveGroup(draft) }
    }
}

// MARK: - Déplacer vers un groupe

/// Pour un profil ou pour toute la sélection.
struct MoveToGroupMenu: View {
    let ids: Set<UUID>
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var profileStore: ProfileStore

    private var currentGroups: Set<String> {
        Set(profileStore.profiles.filter { ids.contains($0.id) }.map(\.groupName))
    }

    var body: some View {
        ForEach(profileStore.groupNames, id: \.self) { name in
            Button(name) { profileVM.move(ids, to: name) }
                .disabled(currentGroups == [name])
        }
        if !profileStore.groupNames.isEmpty { Divider() }
        Button("Créer un groupe…") { profileVM.createGroup(with: ids) }
        if currentGroups != [""] {
            Button("Retirer du groupe") { profileVM.move(ids, to: "") }
        }
    }
}
