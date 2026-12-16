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

    // MARK: - Delete account

    func test_deleteAccount_runsServiceAndResetsProgress() async throws {
        let auth = MockAuthService()
        let repository = InMemoryItemRepository(seedItems: [
            Item(name: "Milk", category: "Dairy", expiryDate: Date().addingTimeInterval(86_400))
        ])
        let service = AccountDeletionService(
            authService: auth, itemRepository: repository, notificationService: InMemoryNotificationService()
        )
        let viewModel = ProfileViewModel(
            user: AuthUser(id: "u1", email: nil, displayName: nil), accountDeletionService: service
        )

        try await viewModel.deleteAccount()

        XCTAssertEqual(auth.deleteAccountCallCount, 1)
        XCTAssertFalse(viewModel.isDeletingAccount)
        let items = try await repository.fetchAll()
        XCTAssertTrue(items.isEmpty)
    }

    func test_deleteAccount_surfacesProviderError() async {
        let auth = MockAuthService()
        auth.deleteAccountError = .requiresRecentLogin
        let service = AccountDeletionService(
            authService: auth, itemRepository: InMemoryItemRepository(), notificationService: InMemoryNotificationService()
        )
        let viewModel = ProfileViewModel(
            user: AuthUser(id: "u1", email: nil, displayName: nil), accountDeletionService: service
        )
        do {
            try await viewModel.deleteAccount()
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? AuthError, .requiresRecentLogin)
        }
        XCTAssertFalse(viewModel.isDeletingAccount)
    }

    func test_deleteAccount_withoutService_throwsInsteadOfPretending() async {
        do {
            try await makeViewModel(name: nil, email: nil).deleteAccount()
            XCTFail("Expected an error")
        } catch {
            XCTAssertNotNil((error as? AuthError)?.errorDescription)
        }
    }
}
