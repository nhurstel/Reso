import XCTest
@testable import Reso

@MainActor
final class ProfileGroupTests: XCTestCase {

    private func profile(_ name: String, group: String = "", isFavorite: Bool = false) -> NetworkProfile {
        var profile = NetworkProfile(name: name, interfaceName: "en0", interfaceDisplayName: "Wi-Fi")
        profile.groupName = group
        profile.isFavorite = isFavorite
        return profile
    }

    private func makeViewModel(_ profiles: [NetworkProfile]) -> ProfileViewModel {
        let store = ProfileStore(storage: .ephemeral())
        store.add(contentsOf: profiles)
        return makeViewModel(store)
    }

    private func makeViewModel(_ store: ProfileStore) -> ProfileViewModel {
        ProfileViewModel(
            profileStore: store, historyStore: HistoryStore(storage: .ephemeral()),
            applier: .test(), networkService: .simulated())
    }

    private func names(_ vm: ProfileViewModel, in group: String) -> [String] {
        vm.profileStore.profiles.filter { $0.groupName == group }.map(\.name).sorted()
    }

    // MARK: - Créer

    func testCreateGroupMovesTheChosenProfiles() throws {
        let (a, b, c) = (profile("A"), profile("B", group: "Studio"), profile("C"))
        let vm = makeViewModel([a, b, c])
        vm.createGroup(with: [a.id])
        var draft = try XCTUnwrap(vm.groupDraft)
        draft.name = "  Tournée "
        draft.members.insert(b.id)
        vm.saveGroup(draft)

        XCTAssertNil(vm.groupDraft)
        XCTAssertEqual(names(vm, in: "Tournée"), ["A", "B"])
        XCTAssertEqual(names(vm, in: ""), ["C"])
        XCTAssertEqual(vm.profileStore.groupNames, ["Studio", "Tournée"], "un groupe vidé reste")
    }

    /// Un nom déjà pris réunirait deux groupes, sans moyen de les séparer ensuite.
    func testGroupWithoutAValidNameIsRefused() throws {
        let (a, b) = (profile("A"), profile("B", group: "Studio"))
        let vm = makeViewModel([a, b])
        vm.createGroup(with: [a.id])
        var draft = try XCTUnwrap(vm.groupDraft)
        for name in ["", "   ", "Studio", "studio "] {
            draft.name = name
            vm.saveGroup(draft)
            XCTAssertNotNil(vm.groupDraft, "« \(name) » doit être refusé")
        }
        XCTAssertEqual(vm.profileStore.groupNames, ["Studio"])
        XCTAssertEqual(names(vm, in: "Studio"), ["B"])
    }

    func testEmptyGroupIsShownKeptAndDeleted() throws {
        let storage = StorageLocation.ephemeral()
        let store = ProfileStore(storage: storage)
        store.add(profile("A"))
        let vm = makeViewModel(store)
        vm.createGroup()
        var draft = try XCTUnwrap(vm.groupDraft)
        draft.name = "Tournée"
        vm.saveGroup(draft)
        XCTAssertNil(vm.groupDraft)
        XCTAssertEqual(vm.groupedProfiles.map(\.id), [.named("Tournée"), .ungrouped])

        vm.searchText = "A"
        XCTAssertEqual(vm.groupedProfiles.map(\.id), [.ungrouped], "une recherche ne montre que ses résultats")
        vm.searchText = ""

        store.flush()
        let reopened = ProfileStore(storage: storage)
        XCTAssertEqual(reopened.groupNames, ["Tournée"], "conservé après la fermeture")
        reopened.deleteGroup("Tournée")
        XCTAssertEqual(reopened.groupNames, [])
        XCTAssertEqual(reopened.profiles.count, 1)
    }

    /// Supprimer ou sortir le dernier profil ne doit pas supprimer le groupe à l'insu de l'utilisateur.
    func testGroupStaysWhenItsLastProfileLeaves() {
        let (a, b) = (profile("A", group: "Studio"), profile("B", group: "Tournée"))
        let vm = makeViewModel([a, b])
        vm.deleteProfile(a)
        vm.move([b.id], to: "")
        XCTAssertEqual(vm.profileStore.groupNames, ["Studio", "Tournée"])
    }

    // MARK: - Modifier et supprimer

    func testEditGroupRenamesAddsAndRemoves() throws {
        let (a, b, c) = (profile("A", group: "Studio"), profile("B", group: "Studio"), profile("C"))
        let vm = makeViewModel([a, b, c])
        vm.editGroup("Studio")
        var draft = try XCTUnwrap(vm.groupDraft)
        XCTAssertEqual(draft.members, [a.id, b.id])
        XCTAssertNil(draft.nameError(existing: vm.profileStore.groupNames), "garder son propre nom est permis")
        draft.name = "STUDIO"
        draft.members = [b.id, c.id]
        vm.saveGroup(draft)

        XCTAssertEqual(names(vm, in: "STUDIO"), ["B", "C"])
        XCTAssertEqual(names(vm, in: ""), ["A"])
    }

    func testDeleteGroupKeepsItsProfiles() {
        let vm = makeViewModel([profile("A", group: "Studio"), profile("B", group: "Tournée")])
        vm.deleteGroup("Studio")
        XCTAssertEqual(vm.profileStore.profiles.count, 2)
        XCTAssertEqual(names(vm, in: ""), ["A"])
        XCTAssertEqual(names(vm, in: "Tournée"), ["B"])
    }

    // MARK: - Liste

    /// Un favori reste dans son groupe, à la place choisie.
    func testFavoriteKeepsItsPlaceInItsGroup() {
        let vm = makeViewModel([
            profile("A", group: "Studio"), profile("B", group: "Studio", isFavorite: true),
            profile("C", isFavorite: true), profile("D")
        ])
        XCTAssertEqual(sections(vm), [["C"], ["A", "B"], ["D"]])
    }

    // MARK: - Glisser-déposer

    private func sections(_ vm: ProfileViewModel) -> [[String]] {
        vm.groupedProfiles.map { $0.profiles.map(\.name) }
    }

    func testDropPlacesTheProfileWhereItWasReleased() {
        let (a, b, c) = (profile("A", group: "Studio"), profile("B", group: "Studio"), profile("C", group: "Studio"))
        let d = profile("D")
        let vm = makeViewModel([a, b, c, d])
        vm.drop([c.id], in: .named("Studio"), near: a.id, after: false)
        XCTAssertEqual(sections(vm), [["C", "A", "B"], ["D"]])
        vm.drop([c.id], in: .named("Studio"), near: a.id, after: true)
        XCTAssertEqual(sections(vm), [["A", "C", "B"], ["D"]])
        vm.drop([d.id], in: .named("Studio"), near: b.id, after: false)
        XCTAssertEqual(sections(vm), [["A", "C", "D", "B"], []])
        vm.drop([a.id], in: .named("Studio"))
        XCTAssertEqual(sections(vm), [["C", "D", "B", "A"], []], "sur le titre : à la fin du groupe")
    }

    /// Un dépôt qui « rebondirait » dans une autre section donnerait l'impression d'un échec.
    func testDropOnFavoritesAndUngroupedStaysThere() {
        let (a, b) = (profile("A", group: "Studio", isFavorite: true), profile("B", isFavorite: true))
        let vm = makeViewModel([a, b])
        vm.drop([a.id], in: .ungrouped)
        XCTAssertEqual(vm.groupedProfiles.map(\.id), [.favorites, .named("Studio"), .ungrouped])
        XCTAssertEqual(sections(vm), [["B"], [], ["A"]])
        vm.drop([a.id], in: .favorites, near: b.id, after: false)
        XCTAssertEqual(sections(vm), [["A", "B"], [], []])
    }

    func testDropMovesTheWholeSelectionInOrder() {
        let all = ["A", "B", "C", "D"].map { profile($0) }
        let vm = makeViewModel(all)
        vm.profileStore.addGroup("Studio")
        vm.toggleProfileSelection(all[3], extend: false)
        vm.toggleProfileSelection(all[1], extend: true)
        XCTAssertEqual(vm.movedIDs(with: all[0]), [all[0].id], "un profil hors de la sélection se déplace seul")
        let moved = vm.movedIDs(with: all[1])
        vm.drop(moved, in: .named("Studio"))
        XCTAssertEqual(sections(vm), [["B", "D"], ["A", "C"]])
        vm.drop([all[0].id], in: .named("Studio"))
        vm.drop(moved, in: .named("Studio"), near: all[1].id)
        XCTAssertEqual(sections(vm), [["B", "D", "A"], ["C"]], "déposée sur elle-même : rien ne change")
    }

    func testMoveGroup() {
        let vm = makeViewModel([profile("A", group: "1"), profile("B", group: "2"), profile("C", group: "3")])
        vm.profileStore.moveGroup("3", near: "1", after: false)
        XCTAssertEqual(vm.profileStore.groupNames, ["3", "1", "2"])
        vm.profileStore.moveGroup("3", near: "1", after: true)
        XCTAssertEqual(vm.profileStore.groupNames, ["1", "3", "2"])
        XCTAssertEqual(sections(vm).prefix(3), [["A"], ["C"], ["B"]])
    }

    func testRenamedGroupKeepsItsPlace() throws {
        let vm = makeViewModel([profile("A", group: "1"), profile("B", group: "2")])
        vm.profileStore.moveGroup("2", near: "1", after: false)
        vm.editGroup("2")
        var draft = try XCTUnwrap(vm.groupDraft)
        draft.name = "Z"
        vm.saveGroup(draft)
        XCTAssertEqual(vm.profileStore.groupNames, ["Z", "1"])
    }

    /// Données de la Beta 1.4 : aucun fichier de groupes, seulement un nom sur chaque profil.
    func testGroupsOfAnOlderVersionAreRecovered() throws {
        let storage = StorageLocation.ephemeral()
        let old = ProfileStore(storage: storage)
        old.add(contentsOf: [profile("A", group: "Tournée"), profile("B", group: "Studio")])
        old.flush()
        try FileManager.default.removeItem(at: old.groupStore.fileURL)
        let store = ProfileStore(storage: storage)
        XCTAssertEqual(store.groupNames, ["Studio", "Tournée"])
        XCTAssertEqual(store.profiles(for: "Tournée").map(\.name), ["A"])
        store.delete(ids: Set(store.profiles(for: "Tournée").map(\.id)))
        XCTAssertEqual(store.groupNames, ["Studio", "Tournée"], "vidé, il reste")
    }

    func testNewProfileStartsInItsGroup() {
        let vm = makeViewModel([])
        vm.addProfile(in: "Studio")
        XCTAssertTrue(vm.showProfileForm)
        XCTAssertEqual(ProfileFormViewModel(editing: vm.profileToEdit, group: vm.newProfileGroup).groupName, "Studio")
        vm.addProfile()
        XCTAssertEqual(vm.newProfileGroup, "", "le groupe précédent ne doit pas être repris")
    }

    /// Majuscule + clic par-dessus un groupe replié : ses profils cachés seraient supprimés avec les autres.
    func testRangeSelectionSkipsHiddenProfiles() {
        let (a, hidden, c) = (profile("A", group: "1"), profile("B", group: "2"), profile("C", group: "3"))
        let vm = makeViewModel([a, hidden, c])
        vm.toggleProfileSelection(a, extend: false)
        vm.selectRange(to: c, in: [a, c])
        XCTAssertEqual(vm.selectedProfiles, [a.id, c.id])
    }

    func testFormTrimsTheGroupName() {
        let form = ProfileFormViewModel(editing: profile("A"))
        form.groupName = " Studio "
        XCTAssertEqual(form.buildProfile().groupName, "Studio")
    }
}

// MARK: - Anciens fichiers

final class RemovedDefaultProfileTests: XCTestCase {

    /// « Profil par défaut » n'existe plus : un fichier qui contient encore la clé doit rester lisible.
    func testFileWithTheOldKeyIsStillRead() throws {
        let json = #"{"name":"Ancien","interfaceName":"en0","interfaceDisplayName":"Wi-Fi","isDefault":true,"isFavorite":true}"#
        let profile = try JSONDecoder().decode(NetworkProfile.self, from: Data(json.utf8))
        XCTAssertEqual(profile.name, "Ancien")
        XCTAssertTrue(profile.isFavorite)
    }
}
