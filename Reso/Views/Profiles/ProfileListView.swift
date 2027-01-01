import SwiftUI

// MARK: - ProfileListView

struct ProfileListView: View {
    @EnvironmentObject var profileVM: ProfileViewModel
    @EnvironmentObject var profileStore: ProfileStore

    @State private var profileToDelete: NetworkProfile?
    @State private var groupToDelete: String?
    @State private var confirmsBatchDelete = false
    /// Collapsed sections, one per line.
    @AppStorage(AppSettings.collapsedGroupsKey) private var collapsedGroups = ""
    @FocusState private var isListFocused: Bool
    @State private var drag: ListDrag?
    @State private var dropMark: DropMark?

    /// In display order, without the collapsed groups.
    private var visibleProfiles: [NetworkProfile] {
        profileVM.groupedProfiles.filter { !isCollapsed($0) }.flatMap(\.profiles)
    }

    /// Without an explicit choice, the screen shows the active profile, otherwise the first one.
    private var displayed: NetworkProfile? {
        profileVM.selectedProfile
            ?? visibleProfiles.first { profileVM.activeProfileIDs.contains($0.id) }
            ?? visibleProfiles.first
    }

    private var hasMultipleSelection: Bool { profileVM.selectedProfiles.count > 1 }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                list.frame(width: DashboardTheme.listWidth)
                Rule(axis: .vertical)
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .confirmationDialog(
            "Delete “\(profileToDelete?.name ?? "")”?",
            isPresented: Binding(get: { profileToDelete != nil }, set: { if !$0 { profileToDelete = nil } }),
            titleVisibility: .visible,
            presenting: profileToDelete
        ) { profile in
            Button("Delete Profile", role: .destructive) { profileVM.deleteProfile(profile) }
            Button("Keep Profile", role: .cancel) {}
        } message: { _ in
            Text("The profile will be permanently deleted. The Mac’s network configuration does not change.")
        }
        .confirmationDialog(
            "Delete \(profileVM.selectedProfiles.count) profiles?",
            isPresented: $confirmsBatchDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Profiles", role: .destructive) { profileVM.deleteSelectedProfiles() }
            Button("Keep Profiles", role: .cancel) {}
        } message: {
            Text("The profiles will be permanently deleted. The Mac’s network configuration does not change.")
        }
        .confirmationDialog(
            "Delete the group “\(groupToDelete ?? "")”?",
            isPresented: Binding(get: { groupToDelete != nil }, set: { if !$0 { groupToDelete = nil } }),
            titleVisibility: .visible,
            presenting: groupToDelete
        ) { group in
            Button("Delete Group", role: .destructive) { profileVM.deleteGroup(group) }
            Button("Keep Group", role: .cancel) {}
        } message: { _ in
            Text("Its profiles are kept, without a group.")
        }
    }

    // MARK: - Actions

    /// Create first, then exchange files.
    private var actions: [IconAction] {
        let isEmpty = profileStore.profiles.isEmpty
        return [
            IconAction(title: String(localized: "New Profile"), symbol: "plus", shortcut: "⌘N", action: profileVM.addProfile),
            IconAction(title: String(localized: "New Group"), symbol: "folder.badge.plus", shortcut: "⇧⌘N") {
                profileVM.createGroup(with: hasMultipleSelection ? profileVM.selectedProfiles : [])
            },
            IconAction(title: String(localized: "Import"), symbol: "square.and.arrow.down", shortcut: "⇧⌘I", action: profileVM.importProfiles),
            IconAction(title: String(localized: "Export"), symbol: "square.and.arrow.up", shortcut: "⇧⌘E", isDisabled: isEmpty, action: profileVM.exportAllProfiles)
        ]
    }

    // MARK: - List

    private var list: some View {
        VStack(spacing: 0) {
            PageHeader(String(localized: "Profiles"))
            IconToolbar(actions: actions).padding(.horizontal, DashboardTheme.margin)
            SearchField(label: String(localized: "Search profiles"), hint: String(localized: "Name, group, interface or address"), text: $profileVM.searchText)
                .padding(.horizontal, DashboardTheme.margin)
                .padding(.vertical, 12)
            Rule()
            if profileVM.groupedProfiles.isEmpty && profileVM.searchText.isEmpty {
                Spacer(minLength: 0)
            } else if profileVM.groupedProfiles.isEmpty {
                EmptyState(message: String(localized: "No profile found"), detail: String(localized: "Edit or clear the search."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(profileVM.groupedProfiles) { section in
                            groupHeader(section)
                            if !isCollapsed(section) { content(of: section) }
                        }
                    }
                    .padding(.top, 6)
                    .padding(.bottom, DashboardTheme.margin)
                }
                .arrowSelection(isFocused: $isListFocused) { offset in
                    let next = visibleProfiles.map(\.id).neighbor(of: displayed?.id, offset: offset)
                    if let profile = visibleProfiles.first(where: { $0.id == next }) {
                        profileVM.toggleProfileSelection(profile, extend: false)
                    }
                }
            }
        }
    }

    // MARK: - Groups

    /// A search shows all its results, even in a collapsed group.
    private func isCollapsed(_ section: ProfileGroup) -> Bool {
        hasGroupHeaders && profileVM.searchText.isEmpty
            && collapsedGroups.components(separatedBy: "\n").contains(section.key)
    }

    private func toggleCollapse(_ section: ProfileGroup) {
        var keys = collapsedGroups.components(separatedBy: "\n").filter { !$0.isEmpty }
        if keys.contains(section.key) {
            keys.removeAll { $0 == section.key }
        } else {
            keys.append(section.key)
        }
        collapsedGroups = keys.joined(separator: "\n")
    }

    /// A single section without a name: the title would add nothing.
    private var hasGroupHeaders: Bool {
        profileVM.groupedProfiles.count > 1 || profileVM.groupedProfiles.first?.id != .ungrouped
    }

    @ViewBuilder
    private func groupHeader(_ section: ProfileGroup) -> some View {
        if hasGroupHeaders {
            HStack(spacing: 8) {
                Button { toggleCollapse(section) } label: {
                    HStack(spacing: 2) {
                        DisclosureMark(isExpanded: !isCollapsed(section)).caption()
                        ListSectionTitle(title: section.title, count: section.profiles.count)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isCollapsed(section) ? "Collapsed" : "Expanded")

                if case .named(let name) = section.id {
                    Menu { addActions(name) } label: { Image(systemName: "plus").padding(.horizontal, 4) }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Add a profile to the group")
                        .accessibilityLabel("Add a profile to the group \(name)")
                    Menu { groupActions(name) } label: { Text("…").bold().padding(.horizontal, 6) }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Edit or delete the group")
                        .accessibilityLabel("Actions for the group \(name)")
                }
            }
            .contextMenu { if case .named(let name) = section.id { groupActions(name) } }
            .padding(.leading, DashboardTheme.margin)
            .padding(.trailing, DashboardTheme.margin - 6)
            .padding(.top, 12)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
            .modifier(GroupDrag(section: section, drag: $drag))
            .modifier(DropZone(target: section.key, drag: $drag, mark: $dropMark) { drag, half in
                switch (drag, section.id) {
                case (.profiles, _):                       return .inside
                case (.group(let moved), .named(let name)): return moved == name ? nil : .edge(half)
                case (.group, _):                          return nil
                }
            } onDrop: { drag, place in
                switch (drag, section.id) {
                case (.profiles(let ids), _):
                    profileVM.drop(ids, in: section.id)
                case (.group(let moved), .named(let name)):
                    profileStore.moveGroup(moved, near: name, after: place == .edge(.bottom))
                default:
                    break
                }
            })
            .accessibilityActions { if case .named(let name) = section.id { moveActions(name) } }
        }
    }

    /// Equivalent of drag and drop for VoiceOver.
    @ViewBuilder
    private func moveActions(_ name: String) -> some View {
        let names = profileStore.groupNames
        if let index = names.firstIndex(of: name) {
            if index > 0 {
                Button("Move Group Up") { profileStore.moveGroup(name, near: names[index - 1], after: false) }
            }
            if index < names.count - 1 {
                Button("Move Group Down") { profileStore.moveGroup(name, near: names[index + 1], after: true) }
            }
        }
    }

    /// Profiles of the other groups, then direct creation in this one.
    @ViewBuilder
    private func addActions(_ name: String) -> some View {
        let others = profileStore.profiles.filter { $0.groupName != name }
        ForEach(others) { profile in
            Button(profile.groupName.isEmpty ? profile.name : "\(profile.name) (\(profile.groupName))") {
                profileVM.move([profile.id], to: name)
            }
        }
        if !others.isEmpty { Divider() }
        Button("New Profile…") { profileVM.addProfile(in: name) }
    }

    @ViewBuilder
    private func content(of section: ProfileGroup) -> some View {
        ForEach(section.profiles) { row($0, in: section) }
        if section.profiles.isEmpty, case .named = section.id {
            Text("Empty group. Drag a profile here.")
                .caption()
                .padding(.horizontal, DashboardTheme.margin)
                .padding(.vertical, DashboardTheme.rowSpacing)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .modifier(DropZone(target: "empty\(section.key)", drag: $drag, mark: $dropMark) { drag, _ in
                    if case .profiles = drag { return .inside } else { return nil }
                } onDrop: { drag, _ in
                    if case .profiles(let ids) = drag { profileVM.drop(ids, in: section.id) }
                })
        }
    }

    @ViewBuilder
    private func groupActions(_ name: String) -> some View {
        Button("Edit Group…") { profileVM.editGroup(name) }
        Button("Delete Group…", role: .destructive) { groupToDelete = name }
    }

    // MARK: - Rows

    private func row(_ profile: NetworkProfile, in section: ProfileGroup) -> some View {
        ProfileRow(
            profile: profile,
            isSelected: hasMultipleSelection
                ? profileVM.selectedProfiles.contains(profile.id)
                : displayed?.id == profile.id,
            isActive: profileVM.activeProfileIDs.contains(profile.id),
            operation: profileVM.operation,
            onSelect: { select(profile) },
            onApply: { profileVM.applyProfile(profile) })
        .contextMenu {
            Button("Apply Profile") { profileVM.applyProfile(profile) }
                .disabled(profileVM.isApplying)
            Divider()
            Button("Edit Profile…") { profileVM.editProfile(profile) }
            ProfileSecondaryActions(profile: profile) { profileToDelete = profile }
        }
        .onDrag {
            dropMark = nil
            let drag = ListDrag.profiles(profileVM.movedIDs(with: profile))
            self.drag = drag
            return drag.provider
        }
        .modifier(DropZone(target: profile.id.uuidString, drag: $drag, mark: $dropMark) { drag, half in
            guard case .profiles(let ids) = drag, !ids.contains(profile.id) else { return nil }
            return .edge(half)
        } onDrop: { drag, place in
            guard case .profiles(let ids) = drag else { return }
            profileVM.drop(ids, in: section.id, near: profile.id, after: place == .edge(.bottom))
        })
    }

    private func select(_ profile: NetworkProfile) {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift) {
            profileVM.selectRange(to: profile, in: visibleProfiles)
        } else {
            profileVM.toggleProfileSelection(profile, extend: flags.contains(.command))
        }
        isListFocused = true
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        if hasMultipleSelection {
            multipleSelection
        } else if let profile = displayed {
            ProfileDetailView(profile: profile) { profileToDelete = profile }
        } else if profileStore.profiles.isEmpty {
            firstProfile
        } else {
            EmptyState(message: String(localized: "No profile selected"), detail: String(localized: "Select a profile in the list."))
        }
    }

    private var firstProfile: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: DashboardTheme.titleSpacing) {
                Text("No profiles").bold()
                Text("A profile contains the IP, DNS and proxy settings of an interface.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button("New Profile") { profileVM.addProfile() }.buttonStyle(.prominent)
                Button("Import Profiles…") { profileVM.importProfiles() }.buttonStyle(.framed)
            }
        }
        .padding(DashboardTheme.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var multipleSelection: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(String(localized: "Selected profiles: \(profileVM.selectedProfiles.count) of \(profileStore.profiles.count)"))
            HStack(spacing: 10) {
                Menu { MoveToGroupMenu(ids: profileVM.selectedProfiles) } label: { Text("Move to  ▾") }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Move to a group")
                Button("Delete…") { confirmsBatchDelete = true }
                    .accessibilityLabel("Delete the selected profiles")
                Button("Clear Selection") { profileVM.selectedProfiles = [] }
            }
            .buttonStyle(.framed)
            .padding(.horizontal, DashboardTheme.margin)
            .padding(.bottom, 14)
            Rule()
            ScrollView {
                VStack(alignment: .leading, spacing: DashboardTheme.rowSpacing) {
                    ForEach(profileVM.selectedProfileObjects) { Text($0.name) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DashboardTheme.margin)
            }
        }
    }
}

/// A group is moved by its title. Favorites and No group keep their place.
private struct GroupDrag: ViewModifier {
    let section: ProfileGroup
    @Binding var drag: ListDrag?

    func body(content: Content) -> some View {
        if case .named(let name) = section.id {
            content.onDrag {
                let item = ListDrag.group(name)
                drag = item
                return item.provider
            }
        } else {
            content
        }
    }
}

private extension ProfileGroup {
    var title: String { group.isEmpty ? String(localized: "No group") : group }

    /// Identifies the section in the preferences, where these values are stored: never translate them.
    var key: String {
        switch id {
        case .favorites:       return ":favoris"
        case .ungrouped:       return ":sans-groupe"
        case .named(let name): return "=\(name)"
        }
    }
}

// MARK: - Secondary actions

/// Shared by the context menu of the list and the menu of the detail.
struct ProfileSecondaryActions: View {
    let profile: NetworkProfile
    let onDelete: () -> Void
    @EnvironmentObject var profileVM: ProfileViewModel

    var body: some View {
        Button("Duplicate Profile") { profileVM.duplicateProfile(profile) }
        Button(profile.isFavorite ? "Remove from Favorites" : "Add to Favorites") {
            profileVM.toggleFavorite(profile)
        }
        Menu("Move to Group") { MoveToGroupMenu(ids: profileVM.movedIDs(with: profile)) }
        Button("Export Profile…") { profileVM.exportProfile(profile) }
        Divider()
        Button("Delete Profile…", role: .destructive, action: onDelete)
    }
}

// MARK: - Icon

/// The color chosen by the user identifies the profile; the name always comes with it.
struct ProfileIcon: View {
    let icon: String
    let color: ProfileColor
    var size: CGFloat = 13

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size))
            .foregroundStyle(color.color)
            .frame(width: size + 7)
            .accessibilityHidden(true)
    }
}

// MARK: - Row

private struct ProfileRow: View {
    let profile: NetworkProfile
    let isSelected: Bool
    let isActive: Bool
    let operation: ProfileViewModel.Operation?
    let onSelect: () -> Void
    let onApply: () -> Void
    @State private var isHovered = false
    @FocusState private var isApplyFocused: Bool

    private var isBusy: Bool { operation == .apply(profile.id) }

    var body: some View {
        HStack(spacing: 8) {
            // Real button: reachable with the keyboard and announced by VoiceOver.
            Button(action: onSelect) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    ProfileIcon(icon: profile.icon, color: profile.profileColor)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile.isFavorite ? "\(profile.name) ★" : profile.name)
                            .accessibilityLabel(profile.isFavorite ? String(localized: "\(profile.name), favorite") : profile.name)
                        Text("\(profile.summary), \(profile.interfaceDisplayName)")
                            .caption()
                            .monospacedDigit()
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if isActive && !isBusy {
                StatusLabel(.normal, String(localized: "Active"))
            } else {
                // Shown on the target row only: repeated everywhere, it cluttered the list.
                ActionButton(String(localized: "Apply"), isBusy: isBusy, action: onApply)
                    .buttonStyle(.compact)
                    .focused($isApplyFocused)
                    .disabled(operation != nil && !isBusy)
                    .opacity(isHovered || isSelected || isApplyFocused || isBusy ? 1 : 0)
                    .help("Apply the profile “\(profile.name)”")
                    .accessibilityLabel("Apply the profile \(profile.name)")
            }
        }
        .modifier(RowStyle(isSelected: isSelected, isHovered: isHovered, hasRule: false))
        .onHover { isHovered = $0 }
    }
}

// MARK: - Preview

#Preview {
    ProfileListView()
        .environmentObject(ProfileViewModel(profileStore: ProfileStore(storage: .ephemeral()), historyStore: HistoryStore(storage: .ephemeral()), applier: .preview(), networkService: NetworkService()))
        .environmentObject(ProfileStore(storage: .ephemeral()))
        .appSurface()
        .frame(width: 800, height: 500)
}
