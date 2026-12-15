import XCTest
@testable import KeepFresh

@MainActor
final class AccountDeletionServiceTests: XCTestCase {

    private func makeItem() -> Item {
        Item(
            name: "Milk",
            category: "Dairy",
            expiryDate: Date().addingTimeInterval(10 * 86_400),
            reminderDaysBefore: 1
        )
    }

    func test_deleteAccount_deletesAccountThenWipesItemsAndReminders() async throws {
        let item = makeItem()
        let auth = MockAuthService()
        let repository = InMemoryItemRepository(seedItems: [item])
        let notifications = InMemoryNotificationService()
        _ = await notifications.reschedule(for: item)
        XCTAssertFalse(notifications.scheduled.isEmpty, "precondition")

        let service = AccountDeletionService(
            authService: auth, itemRepository: repository, notificationService: notifications
        )
        try await service.deleteAccount()

        XCTAssertEqual(auth.deleteAccountCallCount, 1)
        let remaining = try await repository.fetchAll()
        XCTAssertTrue(remaining.isEmpty)
        XCTAssertTrue(notifications.scheduled.isEmpty)
    }

    func test_deleteAccount_whenProviderRefuses_keepsLocalData() async throws {
        let item = makeItem()
        let auth = MockAuthService()
        auth.deleteAccountError = .requiresRecentLogin
        let repository = InMemoryItemRepository(seedItems: [item])
        let notifications = InMemoryNotificationService()
        _ = await notifications.reschedule(for: item)

        let service = AccountDeletionService(
            authService: auth, itemRepository: repository, notificationService: notifications
        )
        do {
            try await service.deleteAccount()
            XCTFail("Expected requiresRecentLogin")
        } catch {
            XCTAssertEqual(error as? AuthError, .requiresRecentLogin)
        }

        let remaining = try await repository.fetchAll()
        XCTAssertEqual(remaining.map(\.id), [item.id])
        XCTAssertFalse(notifications.scheduled.isEmpty)
    }

    func test_requiresRecentLogin_hasActionableMessage() {
        XCTAssertEqual(
            AuthError.requiresRecentLogin.errorDescription,
            "For your security, sign out and sign in again, then delete your account."
        )
    }
}
