import XCTest
@testable import KeepFresh

@MainActor
final class ItemOpeningServiceTests: XCTestCase {

    private struct TestError: Error {}

    /// Wraps the in-memory repository so a test can make saves fail.
    private final class FlakyItemRepository: ItemRepository {
        let base = InMemoryItemRepository(seedItems: [])
        var failSaves = false
        func fetchAll() async throws -> [Item] { try await base.fetchAll() }
        func item(id: UUID) async throws -> Item? { try await base.item(id: id) }
        func save(_ item: Item) async throws {
            if failSaves { throw TestError() }
            try await base.save(item)
        }
        func delete(id: UUID) async throws { try await base.delete(id: id) }
        func deleteAll() async throws { try await base.deleteAll() }
    }

    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private let calendar = Calendar.current
    private var items: FlakyItemRepository!
    private var notifications: InMemoryNotificationService!
    private var settings: InMemorySettingsStore!
    private var service: ItemOpeningService!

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

    private func setUp(with item: Item, catalog: [ProductCatalog.Entry] = []) async throws -> Item {
        items = FlakyItemRepository()
        notifications = InMemoryNotificationService()
        settings = InMemorySettingsStore()
        try await items.base.save(item)
        service = ItemOpeningService(
            itemRepository: try await syncedRepository(items), settingsStore: settings,
            catalog: ProductCatalog(entries: catalog), now: { [unowned self] in self.clock }
        )
        return item
    }

    private func makeItem(_ name: String = "Milk", expiresInDays days: Double = 20) -> Item {
        Item(name: name, category: "Dairy", quantity: 1, unit: .piece,
             expiryDate: clock.addingTimeInterval(days * 86_400), reminderDaysBefore: 3,
             createdAt: clock.addingTimeInterval(-86_400), updatedAt: clock.addingTimeInterval(-86_400))
    }

    private func stored(_ item: Item) async throws -> Item {
        let found = try await items.item(id: item.id)
        return try XCTUnwrap(found)
    }

    // MARK: Open

    func test_open_savesOpenedInfoAndKeepsPrintedDate() async throws {
        let item = try await setUp(with: makeItem())
        clock += 60
        _ = try await service.open(item, days: 5, on: clock)

        let opened = try await stored(item)
        XCTAssertEqual(opened.openedAt, clock)
        XCTAssertEqual(opened.openedShelfLifeDays, 5)
        XCTAssertEqual(opened.expiryDate, item.expiryDate, "The printed date is kept")
        XCTAssertEqual(opened.updatedAt, clock)
        XCTAssertEqual(
            calendar.startOfDay(for: opened.effectiveExpiryDate),
            calendar.date(byAdding: .day, value: 5, to: calendar.startOfDay(for: clock))
        )
    }

    func test_open_movesTheReminderToTheOpenedDate() async throws {
        let item = try await setUp(with: makeItem())
        let printedID = NotificationScheduling.identifier(for: item)
        let pending1 = await scheduledIDs()
        XCTAssertTrue(pending1.contains(printedID))

        _ = try await service.open(item, days: 5, on: clock)

        let opened = try await stored(item)
        let openedID = NotificationScheduling.identifier(for: opened)
        XCTAssertNotEqual(openedID, printedID)
        let pending2 = await scheduledIDs()
        XCTAssertEqual(pending2, [openedID])
    }

    func test_open_whenPrintedDateComesFirst_keepsPrintedReminder() async throws {
        let item = try await setUp(with: makeItem(expiresInDays: 10))
        let printedID = NotificationScheduling.identifier(for: item)
        _ = try await service.open(item, days: 30, on: clock)
        let pending3 = await scheduledIDs()
        XCTAssertEqual(pending3, [printedID])
    }

    func test_open_expiredItemIsAllowed() async throws {
        let item = try await setUp(with: makeItem(expiresInDays: -3))
        _ = try await service.open(item, days: 5, on: clock)
        let opened = try await stored(item)
        XCTAssertTrue(opened.isOpened)
        XCTAssertEqual(opened.status(referenceDate: clock), .expired, "The printed date still comes first")
    }

    func test_open_clampsDays() async throws {
        let item = try await setUp(with: makeItem())
        _ = try await service.open(item, days: 0, on: clock)
        let opened = try await stored(item)
        XCTAssertEqual(opened.openedShelfLifeDays, 1)
    }

    func test_open_remembersDaysForNextTime() async throws {
        let item = try await setUp(with: makeItem("Oat Milk"), catalog: [
            ProductCatalog.Entry(id: "oat-milk", name: "Oat Milk", category: "Dairy", synonyms: [], image: nil, openedDays: 10),
        ])
        XCTAssertEqual(service.suggestedDays(for: item), 10)
        _ = try await service.open(item, days: 4, on: clock)
        XCTAssertEqual(settings.settings.openedDaysByNameKey[ItemNameKey.key(for: "oat milk")], 4)
        XCTAssertEqual(service.suggestedDays(for: makeItem("OAT MILK")), 4)
    }

    func test_open_whenSaveFails_throwsAndKeepsPrintedReminder() async throws {
        let item = try await setUp(with: makeItem())
        items.failSaves = true
        do {
            _ = try await service.open(item, days: 5, on: clock)
            XCTFail("Expected an error")
        } catch is TestError {}
        let unchanged = try await stored(item)
        XCTAssertFalse(unchanged.isOpened)
        let pending4 = await scheduledIDs()
        XCTAssertEqual(pending4, [NotificationScheduling.identifier(for: item)])
        XCTAssertNil(settings.settings.openedDaysByNameKey[ItemNameKey.key(for: item.name)])
    }

    // MARK: Undo

    func test_undo_restoresItemAndReminder() async throws {
        let item = try await setUp(with: makeItem())
        clock += 60
        let receipt = try await service.open(item, days: 5, on: clock)
        try await service.undo(receipt)

        let restored = try await stored(item)
        XCTAssertEqual(restored, item)
        let pending5 = await scheduledIDs()
        XCTAssertEqual(pending5, [NotificationScheduling.identifier(for: item)])
    }

    func test_undo_afterLaterEdit_isRefused() async throws {
        let item = try await setUp(with: makeItem())
        let receipt = try await service.open(item, days: 5, on: clock)
        var edited = try await stored(item)
        edited.note = "Edited"
        edited.updatedAt = clock + 120
        try await items.save(edited)

        do {
            try await service.undo(receipt)
            XCTFail("Expected itemChanged")
        } catch let error as OpeningError {
            XCTAssertEqual(error, .itemChanged)
        }
        let kept = try await stored(item)
        XCTAssertEqual(kept.note, "Edited")
    }

    func test_undo_afterDelete_isRefused() async throws {
        let item = try await setUp(with: makeItem())
        let receipt = try await service.open(item, days: 5, on: clock)
        try await items.delete(id: item.id)
        do {
            try await service.undo(receipt)
            XCTFail("Expected itemChanged")
        } catch let error as OpeningError {
            XCTAssertEqual(error, .itemChanged)
        }
    }

    // MARK: Undo Opened (menu)

    func test_clearOpened_restoresPrintedDateAndReminder() async throws {
        let item = try await setUp(with: makeItem())
        _ = try await service.open(item, days: 5, on: clock)
        clock += 60
        let opened = try await stored(item)
        let sealed = try await service.clearOpened(opened)

        XCTAssertFalse(sealed.isOpened)
        XCTAssertNil(sealed.openedShelfLifeDays)
        XCTAssertEqual(sealed.effectiveExpiryDate, item.expiryDate)
        let saved = try await stored(item)
        XCTAssertEqual(saved, sealed)
        let pending6 = await scheduledIDs()
        XCTAssertEqual(pending6, [NotificationScheduling.identifier(for: item)])
    }
}

// MARK: - Multi-pack split

@MainActor
final class ItemOpeningSplitTests: XCTestCase {

    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var items: InMemoryItemRepository!
    private var notifications: InMemoryNotificationService!
    private var service: ItemOpeningService!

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

    private func setUp(quantity: Double, unit: Item.Unit = .piece) async throws -> Item {
        items = InMemoryItemRepository(seedItems: [])
        notifications = InMemoryNotificationService()
        let item = Item(name: "Yogurt", category: "Dairy", quantity: quantity, unit: unit,
                        expiryDate: clock.addingTimeInterval(20 * 86_400), reminderDaysBefore: 3,
                        createdAt: clock.addingTimeInterval(-86_400), updatedAt: clock.addingTimeInterval(-86_400))
        try await items.save(item)
        service = ItemOpeningService(
            itemRepository: try await syncedRepository(items),
            settingsStore: InMemorySettingsStore(), catalog: ProductCatalog(entries: []),
            now: { [unowned self] in self.clock }
        )
        return item
    }

    func test_canSplitOnOpening_onlyCountedMultiPacks() {
        func item(_ quantity: Double, _ unit: Item.Unit) -> Item {
            Item(name: "X", category: "Dairy", quantity: quantity, unit: unit, expiryDate: clock)
        }
        XCTAssertTrue(item(6, .piece).canSplitOnOpening)
        XCTAssertTrue(item(2, .pack).canSplitOnOpening)
        XCTAssertFalse(item(1, .piece).canSplitOnOpening)
        XCTAssertFalse(item(1.5, .box).canSplitOnOpening)
        XCTAssertFalse(item(500, .gram).canSplitOnOpening)
        XCTAssertFalse(item(2, .liter).canSplitOnOpening)
        var opened = item(6, .piece)
        opened.openedAt = clock
        opened.openedShelfLifeDays = 3
        XCTAssertFalse(opened.canSplitOnOpening)
    }

    func test_splitOne_createsOpenedUnitAndKeepsRestSealed() async throws {
        let pack = try await setUp(quantity: 6)
        let printedID = NotificationScheduling.identifier(for: pack)
        clock += 60
        // 5 days, so the unit's reminder (3 days before) is still ahead.
        let receipt = try await service.open(pack, days: 5, on: clock, splitOne: true)

        let all = try await items.fetchAll()
        XCTAssertEqual(all.count, 2)
        let rest = try XCTUnwrap(all.first { $0.id == pack.id })
        let opened = try XCTUnwrap(all.first { $0.id == receipt.openedItemID })
        XCTAssertEqual(rest.quantity, 5)
        XCTAssertFalse(rest.isOpened)
        XCTAssertEqual(rest.expiryDate, pack.expiryDate)
        XCTAssertEqual(opened.quantity, 1)
        XCTAssertEqual(opened.openedShelfLifeDays, 5)
        XCTAssertEqual(opened.expiryDate, pack.expiryDate, "The printed date is kept on the unit too")
        XCTAssertEqual(opened.name, pack.name)
        let pending7 = await scheduledIDs()
        XCTAssertEqual(
            pending7,
            [printedID, NotificationScheduling.identifier(for: opened)]
        )
        XCTAssertEqual(receipt.confirmationMessage, "Opened 1 of 6 Yogurt")
    }

    func test_splitOne_onWeight_opensWholeItem() async throws {
        let cheese = try await setUp(quantity: 500, unit: .gram)
        let receipt = try await service.open(cheese, days: 3, on: clock, splitOne: true)
        XCTAssertNil(receipt.split)
        let all = try await items.fetchAll()
        XCTAssertEqual(all.count, 1)
        XCTAssertTrue(all[0].isOpened)
        XCTAssertEqual(all[0].quantity, 500)
    }

    func test_undoSplit_restoresPackAndRemovesUnit() async throws {
        let pack = try await setUp(quantity: 6)
        clock += 60
        let receipt = try await service.open(pack, days: 3, on: clock, splitOne: true)
        try await service.undo(receipt)

        let all = try await items.fetchAll()
        XCTAssertEqual(all, [pack])
        let pending8 = await scheduledIDs()
        XCTAssertEqual(pending8, [NotificationScheduling.identifier(for: pack)])
    }

    func test_undoSplit_afterOpenedUnitChanged_isRefused() async throws {
        let pack = try await setUp(quantity: 6)
        let receipt = try await service.open(pack, days: 3, on: clock, splitOne: true)
        let unit = try await items.item(id: receipt.openedItemID)
        var edited = try XCTUnwrap(unit)
        edited.updatedAt = clock + 300
        try await items.save(edited)

        do {
            try await service.undo(receipt)
            XCTFail("Expected itemChanged")
        } catch let error as OpeningError {
            XCTAssertEqual(error, .itemChanged)
        }
        let count = try await items.fetchAll().count
        XCTAssertEqual(count, 2)
    }
}
