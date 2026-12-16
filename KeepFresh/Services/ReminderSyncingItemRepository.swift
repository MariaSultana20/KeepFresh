import Foundation

/// Wraps an `ItemRepository` and calls `onChange` after every successful
/// write. `AppCoordinator` hands this to every screen and service, so any
/// save or delete, wherever it comes from, re-plans the reminders; no
/// feature code schedules or cancels them itself.
@MainActor
final class ReminderSyncingItemRepository: ItemRepository {

    private let base: ItemRepository
    private let onChange: @MainActor () -> Void

    init(wrapping base: ItemRepository, onChange: @escaping @MainActor () -> Void) {
        self.base = base
        self.onChange = onChange
    }

    func fetchAll() async throws -> [Item] {
        try await base.fetchAll()
    }

    func item(id: UUID) async throws -> Item? {
        try await base.item(id: id)
    }

    func save(_ item: Item) async throws {
        try await base.save(item)
        onChange()
    }

    func delete(id: UUID) async throws {
        try await base.delete(id: id)
        onChange()
    }

    func deleteAll() async throws {
        try await base.deleteAll()
        onChange()
    }
}
