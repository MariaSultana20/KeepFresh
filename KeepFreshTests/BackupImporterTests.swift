import XCTest
@testable import KeepFresh

@MainActor
final class BackupImporterTests: XCTestCase {

    private let old = Date(timeIntervalSince1970: 1_790_000_000)
    private let new = Date(timeIntervalSince1970: 1_795_000_000)

    private var items: InMemoryItemRepository!
    private var events: InMemoryItemEventRepository!
    private var shopping: InMemoryShoppingListRepository!
    private var settings: InMemorySettingsStore!
    private var images: InMemoryProductImageService!

    private func makeImporter(
        items seedItems: [Item] = [], events seedEvents: [ItemEvent] = [], shopping seedLines: [ShoppingListItem] = []
    ) -> BackupImporter {
        items = InMemoryItemRepository(seedItems: seedItems)
        events = InMemoryItemEventRepository(seedEvents: seedEvents)
        shopping = InMemoryShoppingListRepository(seedItems: seedLines)
        settings = InMemorySettingsStore()
        images = InMemoryProductImageService()
        return BackupImporter(
            itemRepository: items, eventRepository: events, shoppingListRepository: shopping,
            settingsStore: settings, productImageService: images, notificationCenter: NotificationCenter()
        )
    }

    private func item(_ name: String, id: UUID = UUID(), updatedAt: Date) -> Item {
        Item(id: id, name: name, category: "Dairy", expiryDate: new, updatedAt: updatedAt)
    }

    private func event(_ name: String) -> ItemEvent {
        ItemEvent(
            itemID: UUID(), itemName: name, category: "Dairy", quantity: 1, unit: .piece,
            kind: .used, date: old, statusAtEvent: .good, daysFromExpiry: 1
        )
    }

    private func backup(items: [Item] = [], events: [ItemEvent] = [], shopping: [ShoppingListItem] = [], settings: AppSettings = AppSettings()) -> Backup {
        Backup(exportedAt: new, appVersion: "1.0", items: items, events: events, shoppingList: shopping, settings: settings)
    }

    func test_merge_addsMissing_andNewerEditWins() async throws {
        let shared = UUID()
        let localOnly = item("Local", updatedAt: old)
        let importer = makeImporter(items: [item("Milk (old)", id: shared, updatedAt: old), localOnly])

        let result = try await importer.importBackup(
            backup(items: [item("Milk (new)", id: shared, updatedAt: new), item("Bread", updatedAt: old)]), mode: .merge
        )

        let names = try await items.fetchAll().map(\.name).sorted()
        XCTAssertEqual(names, ["Bread", "Local", "Milk (new)"])
        XCTAssertEqual(result.itemsImported, 2)
        XCTAssertEqual(result.summary, "Imported 2 items")
    }

    func test_merge_keepsTheLocalCopyWhenItIsNewer() async throws {
        let shared = UUID()
        let importer = makeImporter(items: [item("Mine", id: shared, updatedAt: new)])

        let result = try await importer.importBackup(backup(items: [item("Theirs", id: shared, updatedAt: old)]), mode: .merge)

        let names = try await items.fetchAll().map(\.name)
        XCTAssertEqual(names, ["Mine"])
        XCTAssertEqual(result.summary, "Already up to date")
    }

    func test_merge_addsHistoryAndShoppingOnce_andKeepsSettings() async throws {
        let known = event("Known")
        let line = ShoppingListItem(name: "Eggs")
        let importer = makeImporter(events: [known], shopping: [line])
        var theirSettings = AppSettings()
        theirSettings.expiringSoonDays = 3

        let result = try await importer.importBackup(
            backup(events: [known, event("New")], shopping: [line, ShoppingListItem(name: "Flour")], settings: theirSettings),
            mode: .merge
        )

        let eventCount = try await events.allEvents().count
        let lineNames = try await shopping.allItems().map(\.name).sorted()
        XCTAssertEqual(eventCount, 2)
        XCTAssertEqual(lineNames, ["Eggs", "Flour"])
        XCTAssertEqual(result.eventsImported, 1)
        XCTAssertEqual(result.shoppingImported, 1)
        XCTAssertEqual(settings.settings.expiringSoonDays, AppSettings().expiringSoonDays)
    }

    func test_replace_matchesTheBackup_settingsIncluded() async throws {
        let importer = makeImporter(
            items: [item("Local", updatedAt: new)], events: [event("Local")], shopping: [ShoppingListItem(name: "Local")]
        )
        var theirSettings = AppSettings()
        theirSettings.expiringSoonDays = 3

        let result = try await importer.importBackup(
            backup(items: [item("Bread", updatedAt: old)], events: [event("Bread")], shopping: [ShoppingListItem(name: "Flour")], settings: theirSettings),
            mode: .replace
        )

        let itemNames = try await items.fetchAll().map(\.name)
        let eventNames = try await events.allEvents().map(\.itemName)
        let lineNames = try await shopping.allItems().map(\.name)
        XCTAssertEqual(itemNames, ["Bread"])
        XCTAssertEqual(eventNames, ["Bread"])
        XCTAssertEqual(lineNames, ["Flour"])
        XCTAssertEqual(settings.settings.expiringSoonDays, 3)
        XCTAssertEqual(result.summary, "Restored backup · 1 item")
    }

    func test_import_looksUpCatalogPicturesAgain_butKeepsUserPhotos() async throws {
        let importer = makeImporter()
        images.stubbedImageData = Data([7])
        var photo = item("Milk", updatedAt: old)
        photo.imageData = Data([1])
        photo.hasUserPhoto = true

        _ = try await importer.importBackup(backup(items: [item("Rice", updatedAt: old), photo]), mode: .merge)

        let imported = try await items.fetchAll()
        XCTAssertEqual(imported.first { $0.name == "Rice" }?.imageData, Data([7]))
        XCTAssertEqual(imported.first { $0.name == "Milk" }?.imageData, Data([1]))
        XCTAssertEqual(images.requestedNames, ["Rice"])
    }
}
