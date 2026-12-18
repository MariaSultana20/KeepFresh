import Foundation
import SwiftData

/// Stores the shopping list. Separate from `ItemRepository`: list lines
/// aren't stock, and Delete All Items leaves the list alone.
protocol ShoppingListRepository {
    /// Every line, in no particular order; the view model sorts.
    func allItems() async throws -> [ShoppingListItem]
    /// Inserts or replaces the line with the same id.
    func save(_ item: ShoppingListItem) async throws
    /// Ids that don't exist are ignored.
    func delete(ids: [UUID]) async throws
    func deleteAll() async throws
}

/// In-memory `ShoppingListRepository` for tests, previews and demo mode.
actor InMemoryShoppingListRepository: ShoppingListRepository {

    private var itemsByID: [UUID: ShoppingListItem]
    /// Set to make the next write throw, to test failure handling.
    private var saveError: Error?

    init(seedItems: [ShoppingListItem] = []) {
        itemsByID = Dictionary(uniqueKeysWithValues: seedItems.map { ($0.id, $0) })
    }

    func setSaveError(_ error: Error?) {
        saveError = error
    }

    func allItems() async throws -> [ShoppingListItem] {
        Array(itemsByID.values)
    }

    func save(_ item: ShoppingListItem) async throws {
        if let saveError { throw saveError }
        itemsByID[item.id] = item
    }

    func delete(ids: [UUID]) async throws {
        ids.forEach { itemsByID.removeValue(forKey: $0) }
    }

    func deleteAll() async throws {
        itemsByID.removeAll()
    }
}

extension SchemaV2 {
    /// On-disk form of a `ShoppingListItem`. Only
    /// `SwiftDataShoppingListRepository` touches it. The unit is stored as its
    /// raw string, as in `ItemEntity`.
    @Model
    final class ShoppingListItemEntity {
        @Attribute(.unique) var id: UUID
        var name: String
        var nameKey: String
        var category: String?
        var quantity: Double?
        var unitRawValue: String?
        var isChecked: Bool
        var createdAt: Date
        var checkedAt: Date?

        init(item: ShoppingListItem) {
            id = item.id
            name = item.name
            nameKey = item.nameKey
            category = item.category
            quantity = item.quantity
            unitRawValue = item.unit?.rawValue
            isChecked = item.isChecked
            createdAt = item.createdAt
            checkedAt = item.checkedAt
        }

        func update(from item: ShoppingListItem) {
            name = item.name
            nameKey = item.nameKey
            category = item.category
            quantity = item.quantity
            unitRawValue = item.unit?.rawValue
            isChecked = item.isChecked
            createdAt = item.createdAt
            checkedAt = item.checkedAt
        }

        func asItem() -> ShoppingListItem {
            var item = ShoppingListItem(
                id: id, name: name, category: category, quantity: quantity,
                unit: unitRawValue.flatMap(Item.Unit.init(rawValue:)),
                isChecked: isChecked, createdAt: createdAt, checkedAt: checkedAt
            )
            // Keep the stored key, so a later change to the normalisation rule
            // doesn't silently split existing duplicates.
            item.nameKey = nameKey
            return item
        }
    }
}

/// SwiftData-backed shopping list. Main-actor bound because `mainContext`
/// is main-actor isolated, like the other SwiftData repositories.
@MainActor
final class SwiftDataShoppingListRepository: ShoppingListRepository {

    private let modelContext: ModelContext
    private let saver: ModelContextSaver

    /// `saver` is for tests that need a save to fail.
    init(modelContext: ModelContext, saver: @escaping ModelContextSaver = ModelContext.defaultSaver) {
        self.modelContext = modelContext
        self.saver = saver
    }

    func allItems() async throws -> [ShoppingListItem] {
        try modelContext.fetch(FetchDescriptor<ShoppingListItemEntity>()).map { $0.asItem() }
    }

    func save(_ item: ShoppingListItem) async throws {
        let id = item.id
        var descriptor = FetchDescriptor<ShoppingListItemEntity>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        if let existing = try modelContext.fetch(descriptor).first {
            existing.update(from: item)
        } else {
            modelContext.insert(ShoppingListItemEntity(item: item))
        }
        try modelContext.saveOrRollBack(using: saver)
    }

    func delete(ids: [UUID]) async throws {
        guard !ids.isEmpty else { return }
        let descriptor = FetchDescriptor<ShoppingListItemEntity>(predicate: #Predicate { ids.contains($0.id) })
        try modelContext.fetch(descriptor).forEach(modelContext.delete)
        try modelContext.saveOrRollBack(using: saver)
    }

    func deleteAll() async throws {
        // Not `delete(model:)`: that batch delete reaches the store at once,
        // so a failed save couldn't roll it back. Deleting each row keeps
        // the change pending until the save.
        try modelContext.fetch(FetchDescriptor<ShoppingListItemEntity>()).forEach(modelContext.delete)
        try modelContext.saveOrRollBack(using: saver)
    }
}
