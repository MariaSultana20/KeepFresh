import XCTest
@testable import KeepFresh

@MainActor
final class EditProfileViewModelTests: XCTestCase {

    private func makeViewModel(name: String? = "Maria") -> EditProfileViewModel {
        EditProfileViewModel(
            authService: MockAuthService(),
            user: AuthUser(id: "u1", email: "maria@example.com", displayName: name)
        )
    }

    func test_hasChanges_ignoresSurroundingWhitespace() {
        let viewModel = makeViewModel()
        XCTAssertFalse(viewModel.hasChanges(displayName: "  Maria "))
        XCTAssertTrue(viewModel.hasChanges(displayName: "Maria S"))
    }

    func test_canSave_requiresValidChangedName() {
        let viewModel = makeViewModel()
        XCTAssertFalse(viewModel.canSave(displayName: "Maria"), "unchanged")
        XCTAssertFalse(viewModel.canSave(displayName: "   "), "blank")
        XCTAssertTrue(viewModel.canSave(displayName: "Aisha"))
    }

    func test_canSave_whenUserHadNoName() {
        let viewModel = makeViewModel(name: nil)
        XCTAssertEqual(viewModel.initialDisplayName, "")
        XCTAssertFalse(viewModel.canSave(displayName: ""))
        XCTAssertTrue(viewModel.canSave(displayName: "Maria"))
    }

    func test_save_trimsAndReportsUpdatedUser() async {
        let viewModel = makeViewModel()
        let saved = expectation(description: "saved")
        var result: AuthUser?
        viewModel.onSaved = { user in
            result = user
            saved.fulfill()
        }
        viewModel.save(displayName: "  Aisha Rahman ")
        await fulfillment(of: [saved], timeout: 2)
        XCTAssertEqual(result?.displayName, "Aisha Rahman")
        XCTAssertNil(viewModel.errorMessage)
    }
}
