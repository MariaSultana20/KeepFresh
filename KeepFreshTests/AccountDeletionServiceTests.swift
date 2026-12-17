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
        notifications.preload([item])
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

    func test_deleteAccount_resetsSettings() async throws {
        let store = InMemorySettingsStore()
        store.update { $0.expiringSoonDays = 3; $0.appearance = .dark }
        let service = AccountDeletionService(
            authService: MockAuthService(), itemRepository: InMemoryItemRepository(seedItems: []),
            notificationService: InMemoryNotificationService(), settingsStore: store
        )
        try await service.deleteAccount()
        XCTAssertEqual(store.settings, AppSettings())
    }

    func test_deleteAccount_wipesHistory() async throws {
        let event = ItemEvent(
            item: Item(name: "Milk", category: "Dairy", expiryDate: Date()), amount: 1, kind: .used, date: Date()
        )
        let events = InMemoryItemEventRepository(seedEvents: [event])
        let service = AccountDeletionService(
            authService: MockAuthService(), itemRepository: InMemoryItemRepository(seedItems: []),
            notificationService: InMemoryNotificationService(), eventRepository: events
        )
        try await service.deleteAccount()
        let remaining = try await events.allEvents()
        XCTAssertTrue(remaining.isEmpty)
    }

    func test_deleteAccount_wipesShoppingList() async throws {
        let list = InMemoryShoppingListRepository(seedItems: [ShoppingListItem(name: "Milk")])
        let service = AccountDeletionService(
            authService: MockAuthService(), itemRepository: InMemoryItemRepository(seedItems: []),
            notificationService: InMemoryNotificationService(), shoppingListRepository: list
        )
        try await service.deleteAccount()
        let remaining = try await list.allItems()
        XCTAssertTrue(remaining.isEmpty)
    }

    func test_deleteAccount_whenProviderRefuses_keepsSettings() async {
        let store = InMemorySettingsStore()
        store.update { $0.expiringSoonDays = 3 }
        let auth = MockAuthService()
        auth.deleteAccountError = .requiresRecentLogin
        let service = AccountDeletionService(
            authService: auth, itemRepository: InMemoryItemRepository(seedItems: []),
            notificationService: InMemoryNotificationService(), settingsStore: store
        )
        try? await service.deleteAccount()
        XCTAssertEqual(store.settings.expiringSoonDays, 3)
    }

    func test_deleteAccount_whenProviderRefuses_keepsLocalData() async throws {
        let item = makeItem()
        let auth = MockAuthService()
        auth.deleteAccountError = .requiresRecentLogin
        let repository = InMemoryItemRepository(seedItems: [item])
        let notifications = InMemoryNotificationService()
        notifications.preload([item])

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
