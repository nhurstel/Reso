import SwiftUI

// MARK: - GroupEditorView
// Creating and editing a group: its name and, if needed, the profiles it contains.

struct GroupEditorView: View {
    @State var draft: ProfileViewModel.GroupDraft
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var profileStore: ProfileStore

    private var isNew: Bool { draft.original == nil }
    private var canSave: Bool { draft.isValid(existing: profileStore.groupNames) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(isNew ? String(localized: "New group") : String(localized: "Edit group"))
            Rule()
            TextInput(
                label: String(localized: "Name"), text: $draft.name, example: String(localized: "Workshop"),
                error: draft.nameError(existing: profileStore.groupNames), autofocus: true, onSubmit: save)
            .padding(DashboardTheme.margin)
            Text("Profiles, optional: \(draft.members.count) of \(profileStore.profiles.count)")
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
                    Text("Currently in “\(profile.groupName)”").caption()
                }
            }
            .lineLimit(1)
        }
        .toggleStyle(.square)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Spacer()
            Button("Cancel") { profileVM.groupDraft = nil }
                .buttonStyle(.framed)
                .keyboardShortcut(.cancelAction)
            Button(isNew ? "Create Group" : "Save Group", action: save)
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

// MARK: - Moving to a group

/// For one profile or for the whole selection.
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
        Button("New Group…") { profileVM.createGroup(with: ids) }
        if currentGroups != [""] {
            Button("Remove from Group") { profileVM.move(ids, to: "") }
        }
    }
}
