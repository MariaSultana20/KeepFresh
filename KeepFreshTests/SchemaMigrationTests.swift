import SwiftData
import XCTest
@testable import KeepFresh

/// Stores written by earlier builds must open in this one, with their data.
@MainActor
final class SchemaMigrationTests: XCTestCase {

    private var directory: URL!
    private var storeURL: URL { directory.appendingPathComponent("default.store") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SchemaMigrationTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Writes a store exactly as builds before the versioned schema did.
    private func writeV1Store(_ fill: (ModelContext) -> Void) throws {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let container = try ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, url: storeURL)
        )
        let context = ModelContext(container)
        fill(context)
        try context.save()
    }

    func test_v1Store_opensAndKeepsEveryRecord() async throws {
        let itemID = UUID()
        let expiry = Date(timeIntervalSince1970: 1_800_000_000)
        let photo = Data(repeating: 7, count: 200_000) // large enough for external storage
        try writeV1Store { context in
            context.insert(SchemaV1.ItemEntity(
                id: itemID, name: "Milk", category: "Dairy", quantity: 2, unitRawValue: "pcs",
                purchaseDate: nil, expiryDate: expiry, note: "Top shelf", reminderDaysBefore: 3,
                notificationIdentifiers: ["expiry.old"], imageData: photo, hasUserPhoto: true,
                openedAt: nil, openedShelfLifeDays: nil, reminderSnoozedUntil: nil,
                createdAt: expiry, updatedAt: expiry
            ))
            context.insert(SchemaV1.ItemEventEntity(
                id: UUID(), itemID: itemID, itemName: "Yogurt", category: "Dairy", quantity: 1,
                unitRawValue: "pcs", kindRawValue: "used", date: expiry, statusRawValue: "good", daysFromExpiry: 4
            ))
            context.insert(SchemaV1.ShoppingListItemEntity(
                id: UUID(), name: "Bread", nameKey: "bread", category: nil, quantity: nil,
                unitRawValue: nil, isChecked: false, createdAt: expiry, checkedAt: nil
            ))
        }

        let container = try PersistentStore.makeContainer(url: storeURL)
        let context = container.mainContext

        let item = try await SwiftDataItemRepository(modelContext: context).item(id: itemID)
        XCTAssertEqual(item?.name, "Milk")
        XCTAssertEqual(item?.quantity, 2)
        XCTAssertEqual(item?.expiryDate, expiry)
        XCTAssertEqual(item?.note, "Top shelf")
        XCTAssertEqual(item?.reminderDaysBefore, 3)
        XCTAssertEqual(item?.imageData, photo)

        let events = try await SwiftDataItemEventRepository(modelContext: context).allEvents()
        XCTAssertEqual(events.map(\.itemName), ["Yogurt"])

        let lines = try await SwiftDataShoppingListRepository(modelContext: context).allItems()
        XCTAssertEqual(lines.map(\.name), ["Bread"])
    }

    func test_migratedStore_acceptsNewWritesAndReopens() async throws {
        try writeV1Store { _ in }

        let item = Item(name: "Eggs", category: "Dairy", expiryDate: Date(), reminderDaysBefore: 1)
        do {
            let container = try PersistentStore.makeContainer(url: storeURL)
            try await SwiftDataItemRepository(modelContext: container.mainContext).save(item)
        }

        let reopened = try PersistentStore.makeContainer(url: storeURL)
        let stored = try await SwiftDataItemRepository(modelContext: reopened.mainContext).item(id: item.id)
        XCTAssertEqual(stored?.name, "Eggs")
    }

    func test_newStore_opens() throws {
        XCTAssertNoThrow(try PersistentStore.makeContainer(url: storeURL))
    }
}
