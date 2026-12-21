import XCTest
@testable import KeepFresh

@MainActor
final class DataEraseServiceTests: XCTestCase {

    private struct StubError: Error {}

    /// History that can't be deleted, to check the other steps still run.
    private struct FailingEventRepository: ItemEventRepository {
        func record(_ event: ItemEvent) async throws {}
        func events(in interval: DateInterval?) async throws -> [ItemEvent] { [] }
        func delete(id: UUID) async throws {}
        func deleteAll() async throws { throw StubError() }
    }

    private let item = Item(
        name: "Milk", category: "Dairy",
        expiryDate: Date().addingTimeInterval(10 * 86_400), reminderDaysBefore: 1
    )

    private var items: InMemoryItemRepository!
    private var events: InMemoryItemEventRepository!
    private var shopping: InMemoryShoppingListRepository!
    private var notifications: InMemoryNotificationService!
    private var settings: InMemorySettingsStore!

    override func setUp() async throws {
        items = InMemoryItemRepository(seedItems: [item])
        events = InMemoryItemEventRepository(seedEvents: [
            ItemEvent(item: item, amount: 1, kind: .used, date: Date()),
        ])
        shopping = InMemoryShoppingListRepository(seedItems: [ShoppingListItem(name: "Milk")])
        notifications = InMemoryNotificationService()
        notifications.preload([item])
        settings = InMemorySettingsStore()
        settings.update { $0.expiringSoonDays = 3; $0.appearance = .dark }
    }

    private func makeService(eventRepository: ItemEventRepository? = nil) -> DataEraseService {
        DataEraseService(
            itemRepository: items, eventRepository: eventRepository ?? events,
            shoppingListRepository: shopping, notificationService: notifications, settingsStore: settings
        )
    }

    func test_eraseAll_removesEverything() async throws {
        XCTAssertFalse(notifications.scheduled.isEmpty, "precondition")

        try await makeService().eraseAll()

        let remainingItems = try await items.fetchAll()
        let remainingEvents = try await events.allEvents()
        let remainingShopping = try await shopping.allItems()
        XCTAssertTrue(remainingItems.isEmpty)
        XCTAssertTrue(remainingEvents.isEmpty)
        XCTAssertTrue(remainingShopping.isEmpty)
        XCTAssertTrue(notifications.scheduled.isEmpty)
        XCTAssertEqual(settings.settings, AppSettings())
    }

    func test_eraseAll_whenOneStepFails_stillErasesTheRestAndThrows() async throws {
        do {
            try await makeService(eventRepository: FailingEventRepository()).eraseAll()
            XCTFail("Expected the history step's error")
        } catch {
            XCTAssertTrue(error is StubError)
        }

        let remainingItems = try await items.fetchAll()
        let remainingShopping = try await shopping.allItems()
        XCTAssertTrue(remainingItems.isEmpty)
        XCTAssertTrue(remainingShopping.isEmpty, "steps after the failure still run")
        XCTAssertTrue(notifications.scheduled.isEmpty, "no reminder may fire for erased items")
        XCTAssertEqual(settings.settings, AppSettings())
    }

    func test_eraseAll_onEmptyApp_succeeds() async throws {
        items = InMemoryItemRepository(seedItems: [])
        try await makeService().eraseAll()
        let remaining = try await items.fetchAll()
        XCTAssertTrue(remaining.isEmpty)
    }
}
