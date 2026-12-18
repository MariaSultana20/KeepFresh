import SwiftData
import XCTest
@testable import KeepFresh

/// A failed save must leave nothing pending in the shared `mainContext`;
/// otherwise the next repository to save writes it anyway.
@MainActor
final class SaveOrRollBackTests: XCTestCase {

    private struct StubError: Error {}

    /// Fails the next `failures` saves, then saves normally.
    private final class FlakySaver {
        var failures = 0
        var saver: ModelContextSaver {
            { [self] context in
                if failures > 0 {
                    failures -= 1
                    throw StubError()
                }
                try context.save()
            }
        }
    }

    private var container: ModelContainer!
    private var flaky: FlakySaver!
    private var items: SwiftDataItemRepository!
    private var events: SwiftDataItemEventRepository!
    private var shopping: SwiftDataShoppingListRepository!

    override func setUp() async throws {
        container = try ModelContainer(
            for: ItemEntity.self, ItemEventEntity.self, ShoppingListItemEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        flaky = FlakySaver()
        let context = container.mainContext
        items = SwiftDataItemRepository(modelContext: context, saver: flaky.saver)
        events = SwiftDataItemEventRepository(modelContext: context, saver: flaky.saver)
        shopping = SwiftDataShoppingListRepository(modelContext: context, saver: flaky.saver)
    }

    override func tearDown() async throws {
        items = nil; events = nil; shopping = nil; flaky = nil; container = nil
    }

    private func makeItem(_ name: String) -> Item {
        Item(name: name, category: "Dairy", expiryDate: Date().addingTimeInterval(5 * 86_400), reminderDaysBefore: 1)
    }

    /// What's really on disk, read through a fresh context so pending
    /// changes in the main context can't hide anything.
    private func storedItemNames() throws -> [String] {
        try ModelContext(container).fetch(FetchDescriptor<ItemEntity>()).map(\.name).sorted()
    }

    // MARK: Items

    func test_failedSave_leavesNoPendingInsert() async throws {
        flaky.failures = 1
        do {
            try await items.save(makeItem("Milk"))
            XCTFail("Expected the save to fail")
        } catch is StubError {}

        // Fetches include pending changes, so an empty result proves the rollback.
        let fetched = try await items.fetchAll()
        XCTAssertTrue(fetched.isEmpty)
    }

    func test_failedSave_isNotWrittenByTheNextSave() async throws {
        flaky.failures = 1
        _ = try? await items.save(makeItem("Milk"))

        try await items.save(makeItem("Eggs"))

        XCTAssertEqual(try storedItemNames(), ["Eggs"])
    }

    func test_failedSave_isNotWrittenByAnotherRepositorysSave() async throws {
        flaky.failures = 1
        _ = try? await items.save(makeItem("Milk"))

        try await shopping.save(ShoppingListItem(name: "Bread"))

        XCTAssertEqual(try storedItemNames(), [])
    }

    func test_failedUpdate_keepsTheSavedValues() async throws {
        var item = makeItem("Milk")
        try await items.save(item)

        item.name = "Oat Milk"
        flaky.failures = 1
        _ = try? await items.save(item)

        let stored = try await items.item(id: item.id)
        XCTAssertEqual(stored?.name, "Milk")
    }

    func test_failedDelete_keepsTheItem() async throws {
        let item = makeItem("Milk")
        try await items.save(item)

        flaky.failures = 1
        _ = try? await items.delete(id: item.id)
        try await items.save(makeItem("Eggs"))

        XCTAssertEqual(try storedItemNames(), ["Eggs", "Milk"])
    }

    func test_failedDeleteAll_keepsEveryItem() async throws {
        try await items.save(makeItem("Milk"))
        try await items.save(makeItem("Eggs"))

        flaky.failures = 1
        _ = try? await items.deleteAll()
        try await events.deleteAll()

        XCTAssertEqual(try storedItemNames(), ["Eggs", "Milk"])
    }

    // MARK: History and shopping list

    func test_failedRecord_leavesNoEvent() async throws {
        flaky.failures = 1
        _ = try? await events.record(ItemEvent(item: makeItem("Milk"), amount: 1, kind: .used, date: Date()))
        try await items.save(makeItem("Eggs"))

        let all = try await events.allEvents()
        XCTAssertTrue(all.isEmpty)
    }

    func test_failedShoppingSave_leavesNoLine() async throws {
        flaky.failures = 1
        _ = try? await shopping.save(ShoppingListItem(name: "Bread"))
        try await items.save(makeItem("Eggs"))

        let lines = try await shopping.allItems()
        XCTAssertTrue(lines.isEmpty)
    }

    // MARK: Erase All Data

    /// Erase All Data keeps going after a failed step. Before the rollback,
    /// the failed item deletion was written by the history deletion's save,
    /// so items vanished even though the user was told it failed.
    func test_eraseAll_whenItemDeletionFails_itemsStayAndTheErrorIsReported() async throws {
        try await items.save(makeItem("Milk"))
        let service = DataEraseService(
            itemRepository: items, eventRepository: events, shoppingListRepository: shopping,
            notificationService: InMemoryNotificationService(), settingsStore: InMemorySettingsStore()
        )

        flaky.failures = 1
        do {
            try await service.eraseAll()
            XCTFail("Expected the erase to report the failure")
        } catch is StubError {}

        XCTAssertEqual(try storedItemNames(), ["Milk"])
    }
}
