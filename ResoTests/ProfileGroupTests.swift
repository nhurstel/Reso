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
        return ProfileViewModel(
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
        XCTAssertEqual(vm.profileStore.groupNames, ["Tournée"], "un groupe vidé disparaît")
    }

    /// Un nom déjà pris réunirait deux groupes, sans moyen de les séparer ensuite.
    func testDuplicateOrEmptyGroupIsRefused() throws {
        let (a, b) = (profile("A"), profile("B", group: "Studio"))
        let vm = makeViewModel([a, b])
        vm.createGroup(with: [a.id])
        var draft = try XCTUnwrap(vm.groupDraft)
        for name in ["", "   ", "Studio", "studio "] {
            draft.name = name
            vm.saveGroup(draft)
            XCTAssertNotNil(vm.groupDraft, "« \(name) » doit être refusé")
        }
        draft.name = "Tournée"
        draft.members = []
        vm.saveGroup(draft)
        XCTAssertEqual(vm.profileStore.groupNames, ["Studio"])
        XCTAssertEqual(names(vm, in: "Studio"), ["B"])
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

    /// Un favori sortait de son groupe : le ranger dans un groupe n'avait alors aucun effet visible.
    func testFavoriteStaysInItsGroupAndComesFirst() {
        let vm = makeViewModel([
            profile("A", group: "Studio"), profile("B", group: "Studio", isFavorite: true),
            profile("C", isFavorite: true), profile("D")
        ])
        XCTAssertEqual(vm.groupedProfiles.map { $0.profiles.map(\.name) }, [["C"], ["B", "A"], ["D"]])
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
