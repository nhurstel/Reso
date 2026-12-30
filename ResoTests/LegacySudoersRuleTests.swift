import XCTest
@testable import Reso

// MARK: - Règle sudoers des versions précédentes

@MainActor
final class LegacySudoersRuleTests: XCTestCase {

    private final class FakeSystem: @unchecked Sendable {
        var isInstalled = true
        var removeError: Error?
        var client: LegacySudoersRule {
            LegacySudoersRule(isInstalled: { self.isInstalled }, remove: {
                if let error = self.removeError { throw error }
                self.isInstalled = false
            })
        }
    }

    func testNothingIsShownWithoutTheRule() {
        XCTAssertFalse(LegacyRuleViewModel(rule: .absent).isInstalled)
    }

    func testRuleIsReportedUntilItIsRemoved() async {
        let vm = LegacyRuleViewModel(rule: FakeSystem().client)
        XCTAssertTrue(vm.isInstalled)
        await vm.remove()
        XCTAssertFalse(vm.isInstalled)
        XCTAssertNil(vm.errorMessage)
    }

    func testCancelledPromptIsNotAnError() async {
        let system = FakeSystem()
        system.removeError = AppError.privilegeRequired
        let vm = LegacyRuleViewModel(rule: system.client)
        await vm.remove()
        XCTAssertTrue(vm.isInstalled)
        XCTAssertNil(vm.errorMessage)
    }

    func testFailureIsShownAndTheRuleStaysReported() async {
        let system = FakeSystem()
        system.removeError = AppError.sudoersError("refus")
        let vm = LegacyRuleViewModel(rule: system.client)
        await vm.remove()
        XCTAssertTrue(vm.isInstalled)
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertFalse(vm.isWorking)
    }
}
