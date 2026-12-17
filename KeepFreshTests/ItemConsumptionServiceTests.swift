import XCTest
@testable import KeepFresh

@MainActor
final class ItemConsumptionServiceTests: XCTestCase {

    private struct TestError: Error {}

    /// Wraps the in-memory repository so a test can make writes fail.
    private final class FlakyItemRepository: ItemRepository {
        let base: InMemoryItemRepository
        var failSaves = false
        var failDeletes = false
        init(base: InMemoryItemRepository) { self.base = base }
        func fetchAll() async throws -> [Item] { try await base.fetchAll() }
        func item(id: UUID) async throws -> Item? { try await base.item(id: id) }
        func save(_ item: Item) async throws {
            if failSaves { throw TestError() }
            try await base.save(item)
        }
        func delete(id: UUID) async throws {
            if failDeletes { throw TestError() }
            try await base.delete(id: id)
        }
        func deleteAll() async throws { try await base.deleteAll() }
    }

    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var items: FlakyItemRepository!
    private var events: InMemoryItemEventRepository!
    private var notifications: InMemoryNotificationService!
    private var service: ItemConsumptionService!

    /// Reminders follow writes through the same wrapper the app uses.
    private var sync: ReminderSyncService!
    private func syncedRepository(_ base: ItemRepository) async throws -> ItemRepository {
        sync = ReminderSyncService(
            itemRepository: base, notificationService: notifications, settingsStore: InMemorySettingsStore(),
            now: { [unowned self] in self.clock }, debounce: .zero
        )
        try await sync.syncNow()
        return ReminderSyncingItemRepository(wrapping: base) { [unowned self] in self.sync.requestSync() }
    }

    /// Pending reminder ids once the requested sync has run.
    private func scheduledIDs() async -> Set<String> {
        await sync.waitForPendingSync()
        return notifications.scheduledIdentifiers
    }

    private func setUp(with seed: [Item]) async {
        items = FlakyItemRepository(base: InMemoryItemRepository(seedItems: []))
        events = InMemoryItemEventRepository()
        notifications = InMemoryNotificationService()
        for item in seed {
            try? await items.base.save(item)
        }
        service = ItemConsumptionService(
            itemRepository: try! await syncedRepository(items), eventRepository: events,
            now: { [unowned self] in self.clock }
        )
    }

    private func makeItem(_ name: String = "Milk", quantity: Double = 1, unit: Item.Unit = .piece) -> Item {
        Item(name: name, category: "Dairy", quantity: quantity, unit: unit,
             expiryDate: clock.addingTimeInterval(20 * 86_400), reminderDaysBefore: 3,
             createdAt: clock.addingTimeInterval(-86_400), updatedAt: clock.addingTimeInterval(-86_400))
    }

    private func stored(_ item: Item) async throws -> Item? { try await items.item(id: item.id) }

    // MARK: Whole item

    func test_consumeWhole_removesItemRecordsEventAndCancelsReminder() async throws {
        await setUp(with: [makeItem()])
        let item = try await items.fetchAll()[0]
        let pending1 = await scheduledIDs()
        XCTAssertFalse(pending1.isEmpty, "precondition")

        let receipt = try await service.consume(item, kind: .used)

        let remaining = try await stored(item)
        XCTAssertNil(remaining)
        let pending2 = await scheduledIDs()
        XCTAssertTrue(pending2.isEmpty)
        let history = try await events.allEvents()
        XCTAssertEqual(history.count, 1)
        XCTAssertEqual(history.first?.kind, .used)
        XCTAssertEqual(history.first?.quantity, 1)
        XCTAssertEqual(history.first?.itemName, "Milk")
        XCTAssertEqual(receipt.entries.count, 1)
        XCTAssertTrue(receipt.entries[0].removedItem)
    }

    // MARK: Partial

    func test_consumePartial_lowersQuantityAndKeepsReminder() async throws {
        await setUp(with: [makeItem("Eggs", quantity: 6)])
        let item = try await items.fetchAll()[0]

        let receipt = try await service.consume(item, amount: 2, kind: .discarded)

        let reduced = try await stored(item)
        XCTAssertEqual(reduced?.quantity, 4)
        XCTAssertEqual(reduced?.updatedAt, clock)
        let pending3 = await scheduledIDs()
        XCTAssertFalse(pending3.isEmpty)
        let history = try await events.allEvents()
        XCTAssertEqual(history.map(\.quantity), [2])
        XCTAssertEqual(history.map(\.kind), [.discarded])
        XCTAssertFalse(receipt.entries[0].removedItem)
    }

    func test_consumeFractional_nearlyAllCountsAsAll() async throws {
        await setUp(with: [makeItem("Juice", quantity: 1, unit: .liter)])
        let item = try await items.fetchAll()[0]

        _ = try await service.consume(item, amount: 0.99995, kind: .used)

        let remaining = try await stored(item)
        XCTAssertNil(remaining)
        let history = try await events.allEvents()
        XCTAssertEqual(history.map(\.quantity), [1])
    }

    func test_consumeFractional_partialLeavesRest() async throws {
        await setUp(with: [makeItem("Juice", quantity: 1, unit: .liter)])
        let item = try await items.fetchAll()[0]

        _ = try await service.consume(item, amount: 0.25, kind: .used)

        let reduced = try await stored(item)
        XCTAssertEqual(try XCTUnwrap(reduced?.quantity), 0.75, accuracy: 0.000_001)
    }

    func test_consumeZero_isRejected() async throws {
        await setUp(with: [makeItem()])
        let item = try await items.fetchAll()[0]
        do {
            _ = try await service.consume(item, amount: 0, kind: .used)
            XCTFail("Expected invalidAmount")
        } catch {
            XCTAssertEqual(error as? ConsumptionError, .invalidAmount)
        }
        let history = try await events.allEvents()
        XCTAssertTrue(history.isEmpty)
    }

    // MARK: Batch

    func test_consumeBatch_removesAllAndRecordsOneEventEach() async throws {
        await setUp(with: [makeItem("A"), makeItem("B", quantity: 3)])
        let all = try await items.fetchAll()

        let receipt = try await service.consume(all, kind: .used)

        let remaining = try await items.fetchAll()
        XCTAssertTrue(remaining.isEmpty)
        let history = try await events.allEvents()
        XCTAssertEqual(Set(history.map(\.itemName)), ["A", "B"])
        XCTAssertEqual(receipt.entries.count, 2)
    }

    func test_consumeBatch_whenOneFails_putsEarlierOnesBack() async throws {
        await setUp(with: [makeItem("A"), makeItem("B")])
        let all = try await items.fetchAll()
        // The second item's history write fails.
        let failing = CountingFailEventRepository(base: events, failOnCall: 2)
        service = ItemConsumptionService(
            itemRepository: try await syncedRepository(items), eventRepository: failing,
            now: { [unowned self] in self.clock }
        )

        do {
            _ = try await service.consume(all, kind: .used)
            XCTFail("Expected failure")
        } catch {}

        let remaining = try await items.fetchAll()
        XCTAssertEqual(Set(remaining.map(\.name)), ["A", "B"])
        let history = try await events.allEvents()
        XCTAssertTrue(history.isEmpty)
        let pending4 = await scheduledIDs()
        XCTAssertEqual(pending4.count, 2, "restored item gets its reminder back")
    }

    // MARK: Undo

    func test_undoWhole_restoresItemWithSameReminderAndRemovesEvent() async throws {
        await setUp(with: [makeItem()])
        let item = try await items.fetchAll()[0]
        let reminderIDs: Set = [NotificationScheduling.identifier(for: item)]
        let receipt = try await service.consume(item, kind: .used)

        try await service.undo(receipt)

        let restored = try await stored(item)
        XCTAssertEqual(restored, item)
        let pending5 = await scheduledIDs()
        XCTAssertEqual(pending5, reminderIDs)
        let history = try await events.allEvents()
        XCTAssertTrue(history.isEmpty)
    }

    func test_undoPartial_restoresQuantity() async throws {
        await setUp(with: [makeItem("Eggs", quantity: 6)])
        let item = try await items.fetchAll()[0]
        let receipt = try await service.consume(item, amount: 2, kind: .used)

        try await service.undo(receipt)

        let restored = try await stored(item)
        XCTAssertEqual(restored, item)
    }

    func test_undo_afterEdit_isRefused() async throws {
        await setUp(with: [makeItem("Eggs", quantity: 6)])
        let item = try await items.fetchAll()[0]
        let receipt = try await service.consume(item, amount: 2, kind: .used)
        let reduced = try await stored(item)
        var edited = try XCTUnwrap(reduced)
        edited.note = "Free range"
        edited.updatedAt = clock.addingTimeInterval(60)
        try await items.save(edited)

        do {
            try await service.undo(receipt)
            XCTFail("Expected itemChanged")
        } catch {
            XCTAssertEqual(error as? ConsumptionError, .itemChanged)
        }
        let current = try await stored(item)
        XCTAssertEqual(current, edited)
        let history = try await events.allEvents()
        XCTAssertEqual(history.count, 1)
    }

    func test_undoWhole_whenItemCameBack_isRefused() async throws {
        await setUp(with: [makeItem()])
        let item = try await items.fetchAll()[0]
        let receipt = try await service.consume(item, kind: .used)
        try await items.save(item)

        do {
            try await service.undo(receipt)
            XCTFail("Expected itemChanged")
        } catch {
            XCTAssertEqual(error as? ConsumptionError, .itemChanged)
        }
    }

    // MARK: Shopping list offer

    func test_itemToRestock_onlyForLastBatchUsedUp() {
        let milk = makeItem("Milk")
        let otherMilk = makeItem("milk ")
        let bread = makeItem("Bread")
        func receipt(_ kind: ItemEvent.Kind, removed: Bool, _ items: [Item] = [milk]) -> ConsumptionReceipt {
            ConsumptionReceipt(kind: kind, entries: items.map {
                .init(original: $0, amount: 1, eventID: UUID(), resultingUpdatedAt: removed ? nil : clock)
            })
        }

        XCTAssertEqual(receipt(.used, removed: true).itemToRestock(remaining: [bread]), milk)
        // Another batch of the same product is still in stock.
        XCTAssertNil(receipt(.used, removed: true).itemToRestock(remaining: [otherMilk]))
        // Some left, thrown away, or several items at once: no offer.
        XCTAssertNil(receipt(.used, removed: false).itemToRestock(remaining: []))
        XCTAssertNil(receipt(.discarded, removed: true).itemToRestock(remaining: []))
        XCTAssertNil(receipt(.used, removed: true, [milk, bread]).itemToRestock(remaining: []))
    }

    // MARK: Messages

    func test_confirmationMessage() async throws {
        let milk = makeItem("Milk")
        let eggs = makeItem("Eggs", quantity: 6)
        let juice = makeItem("Juice", quantity: 1, unit: .liter)
        func entry(_ item: Item, _ amount: Double, removed: Bool) -> ConsumptionReceipt.Entry {
            .init(original: item, amount: amount, eventID: UUID(), resultingUpdatedAt: removed ? nil : clock)
        }

        XCTAssertEqual(ConsumptionReceipt(kind: .used, entries: [entry(milk, 1, removed: true)]).confirmationMessage,
                       "Milk marked as used")
        XCTAssertEqual(ConsumptionReceipt(kind: .discarded, entries: [entry(milk, 1, removed: true)]).confirmationMessage,
                       "Milk thrown away")
        XCTAssertEqual(ConsumptionReceipt(kind: .used, entries: [entry(eggs, 2, removed: false)]).confirmationMessage,
                       "2 pcs of Eggs marked as used")
        XCTAssertEqual(ConsumptionReceipt(kind: .used, entries: [entry(juice, 0.25, removed: false)]).confirmationMessage,
                       "\(Item.formatQuantity(0.25)) L of Juice marked as used")
        XCTAssertEqual(ConsumptionReceipt(kind: .used, entries: [entry(milk, 1, removed: true), entry(eggs, 6, removed: true)])
                       .confirmationMessage, "2 items marked as used")
    }

    // MARK: Failures

    func test_deleteFails_keepsReminderAndRecordsNothing() async throws {
        await setUp(with: [makeItem()])
        let item = try await items.fetchAll()[0]
        items.failDeletes = true

        do {
            _ = try await service.consume(item, kind: .used)
            XCTFail("Expected failure")
        } catch {
            XCTAssertTrue(error is TestError)
        }
        let pending6 = await scheduledIDs()
        XCTAssertFalse(pending6.isEmpty)
        let history = try await events.allEvents()
        XCTAssertTrue(history.isEmpty)
        let current = try await stored(item)
        XCTAssertEqual(current, item)
    }

    func test_eventWriteFails_rollsBackItemChange() async throws {
        await setUp(with: [makeItem("Eggs", quantity: 6)])
        let item = try await items.fetchAll()[0]
        await events.setRecordError(TestError())

        do {
            _ = try await service.consume(item, amount: 2, kind: .used)
            XCTFail("Expected failure")
        } catch {
            XCTAssertTrue(error is TestError)
        }
        let current = try await stored(item)
        XCTAssertEqual(current, item)
    }

    func test_eventWriteFails_onWholeItem_restoresItemAndReminder() async throws {
        await setUp(with: [makeItem()])
        let item = try await items.fetchAll()[0]
        await events.setRecordError(TestError())

        do {
            _ = try await service.consume(item, kind: .discarded)
            XCTFail("Expected failure")
        } catch {}
        let current = try await stored(item)
        XCTAssertEqual(current, item)
        let pending7 = await scheduledIDs()
        XCTAssertFalse(pending7.isEmpty)
    }
}

/// Fails the Nth `record` call, passing everything else through.
private actor CountingFailEventRepository: ItemEventRepository {
    let base: InMemoryItemEventRepository
    let failOnCall: Int
    private var calls = 0
    init(base: InMemoryItemEventRepository, failOnCall: Int) {
        self.base = base
        self.failOnCall = failOnCall
    }
    func record(_ event: ItemEvent) async throws {
        calls += 1
        if calls == failOnCall { throw URLError(.cannotWriteToFile) }
        try await base.record(event)
    }
    func events(in interval: DateInterval?) async throws -> [ItemEvent] { try await base.events(in: interval) }
    func delete(id: UUID) async throws { try await base.delete(id: id) }
    func deleteAll() async throws { try await base.deleteAll() }
}
