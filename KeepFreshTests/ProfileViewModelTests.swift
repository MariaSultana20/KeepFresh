import XCTest
@testable import KeepFresh

@MainActor
final class ProfileViewModelTests: XCTestCase {

    private let info: [String: Any] = [
        "CFBundleName": "KeepFresh", "CFBundleShortVersionString": "1.2", "CFBundleVersion": "34",
    ]

    private func makeViewModel(name: String?, email: String?) -> ProfileViewModel {
        ProfileViewModel(user: AuthUser(id: "u1", email: email, displayName: name), infoDictionary: info)
    }

    func test_withNameAndEmail_headerShowsNameOverEmail() {
        let viewModel = makeViewModel(name: "Maria Sultana", email: "maria@example.com")
        XCTAssertEqual(viewModel.headerTitle, "Maria Sultana")
        XCTAssertEqual(viewModel.headerSubtitle, "maria@example.com")
        XCTAssertEqual(viewModel.headerAccessibilityLabel, "Maria Sultana, maria@example.com")
        XCTAssertEqual(viewModel.nameRowValue, "Maria Sultana")
    }

    func test_withoutName_headerFallsBackToEmailAndPromptsForName() {
        let viewModel = makeViewModel(name: "   ", email: "maria@example.com")
        XCTAssertEqual(viewModel.headerTitle, "maria@example.com")
        XCTAssertNil(viewModel.headerSubtitle)
        XCTAssertNil(viewModel.nameRowValue)
        XCTAssertEqual(viewModel.initials, "M")
    }

    func test_withNeitherNameNorEmail_usesNeutralTitleAndGlyph() {
        let viewModel = makeViewModel(name: nil, email: nil)
        XCTAssertEqual(viewModel.headerTitle, "Your Account")
        XCTAssertNil(viewModel.headerSubtitle)
        XCTAssertNil(viewModel.email)
        XCTAssertEqual(viewModel.initials, "")
    }

    func test_initials_useFirstAndLastWord() {
        XCTAssertEqual(makeViewModel(name: "maria  rahman sultana", email: nil).initials, "MS")
        XCTAssertEqual(makeViewModel(name: "Aisha", email: nil).initials, "A")
    }

    func test_initials_ignoreEmailStartingWithSymbol() {
        XCTAssertEqual(makeViewModel(name: nil, email: "+tag@example.com").initials, "")
    }

    func test_update_replacesUser() {
        let viewModel = makeViewModel(name: "Old", email: nil)
        viewModel.update(user: AuthUser(id: "u1", email: nil, displayName: "New Name"))
        XCTAssertEqual(viewModel.headerTitle, "New Name")
        XCTAssertEqual(viewModel.initials, "NN")
    }

    func test_versionText() {
        XCTAssertEqual(makeViewModel(name: nil, email: nil).versionText, "KeepFresh 1.2 (34)")
        let noBuild = ProfileViewModel(
            user: AuthUser(id: "u1", email: nil, displayName: nil),
            infoDictionary: ["CFBundleShortVersionString": "1.0"]
        )
        XCTAssertEqual(noBuild.versionText, "KeepFresh 1.0")
    }
}
