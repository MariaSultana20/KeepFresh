import Foundation
import SwiftData

/// SwiftData-backed `ItemRepository` — the "local-only v1" persistence the
/// Build Plan confirms (no Firestore/Storage until there's an actual
/// multi-device need). Owns every mapping between the domain-layer `Item`
/// struct and its on-disk `ItemEntity`.
///
/// `@MainActor`-bound rather than an `actor`: `ModelContext` itself is
/// main-actor-isolated in SwiftData, so fighting that with a custom actor
/// would just add a second layer of hopping for no benefit — call sites
/// (ViewModels) are already `@MainActor` themselves.
@MainActor
final class SwiftDataItemRepository: ItemRepository {

    private let modelContext: ModelContext
    private let saver: ModelContextSaver

    /// `saver` is for tests that need a save to fail.
    init(modelContext: ModelContext, saver: @escaping ModelContextSaver = ModelContext.defaultSaver) {
        self.modelContext = modelContext
        self.saver = saver
    }

    func fetchAll() async throws -> [Item] {
        let descriptor = FetchDescriptor<ItemEntity>(
            sortBy: [SortDescriptor(\.expiryDate, order: .forward)]
        )
        // The store can only sort by the stored printed date; opened items
        // may expire earlier, so re-sort by the effective date in memory.
        // `sorted` is stable, so ties keep the printed-date order.
        return try modelContext.fetch(descriptor)
            .map { $0.asItem() }
            .sorted { $0.effectiveExpiryDate < $1.effectiveExpiryDate }
    }

    func item(id: UUID) async throws -> Item? {
        try entity(id: id)?.asItem()
    }

    func save(_ item: Item) async throws {
        if let existing = try entity(id: item.id) {
            existing.update(from: item)
        } else {
            modelContext.insert(ItemEntity(item: item))
        }
        try modelContext.saveOrRollBack(using: saver)
    }

    func delete(id: UUID) async throws {
        guard let existing = try entity(id: id) else { return }
        modelContext.delete(existing)
        try modelContext.saveOrRollBack(using: saver)
    }

    func deleteAll() async throws {
        // Not `delete(model:)`: that batch delete reaches the store at once,
        // so a failed save couldn't roll it back. Deleting each row keeps
        // the change pending until the save.
        try modelContext.fetch(FetchDescriptor<ItemEntity>()).forEach(modelContext.delete)
        try modelContext.saveOrRollBack(using: saver)
    }

    private func entity(id: UUID) throws -> ItemEntity? {
        var descriptor = FetchDescriptor<ItemEntity>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
