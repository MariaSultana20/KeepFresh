import Foundation
import SwiftData

/// On-disk form of an `ItemEvent`. Only `SwiftDataItemEventRepository`
/// touches it. Enums are stored as raw strings, as in `ItemEntity`, so
/// predicates and the on-disk shape don't depend on enum encoding.
@Model
final class ItemEventEntity {
    @Attribute(.unique) var id: UUID
    var itemID: UUID
    var itemName: String
    var category: String
    var quantity: Double
    var unitRawValue: String
    var kindRawValue: String
    var date: Date
    var statusRawValue: String
    var daysFromExpiry: Int

    init(event: ItemEvent) {
        id = event.id
        itemID = event.itemID
        itemName = event.itemName
        category = event.category
        quantity = event.quantity
        unitRawValue = event.unit.rawValue
        kindRawValue = event.kind.rawValue
        date = event.date
        statusRawValue = event.statusAtEvent.rawValue
        daysFromExpiry = event.daysFromExpiry
    }

    func asEvent() -> ItemEvent {
        ItemEvent(
            id: id,
            itemID: itemID,
            itemName: itemName,
            category: category,
            quantity: quantity,
            unit: Item.Unit(rawValue: unitRawValue) ?? .piece,
            kind: ItemEvent.Kind(rawValue: kindRawValue) ?? .used,
            date: date,
            statusAtEvent: ExpiryStatus(rawValue: statusRawValue) ?? .good,
            daysFromExpiry: daysFromExpiry
        )
    }
}

/// SwiftData-backed history. Main-actor bound for the same reason as
/// `SwiftDataItemRepository`: `mainContext` is main-actor isolated.
@MainActor
final class SwiftDataItemEventRepository: ItemEventRepository {

    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func record(_ event: ItemEvent) async throws {
        modelContext.insert(ItemEventEntity(event: event))
        do {
            try modelContext.save()
        } catch {
            // Don't leave an unsaved insert behind for the next save to pick up.
            modelContext.rollback()
            throw error
        }
    }

    func events(in interval: DateInterval?) async throws -> [ItemEvent] {
        var descriptor = FetchDescriptor<ItemEventEntity>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        if let interval {
            let start = interval.start
            let end = interval.end
            descriptor.predicate = #Predicate { $0.date >= start && $0.date <= end }
        }
        return try modelContext.fetch(descriptor).map { $0.asEvent() }
    }

    func delete(id: UUID) async throws {
        var descriptor = FetchDescriptor<ItemEventEntity>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let existing = try modelContext.fetch(descriptor).first else { return }
        modelContext.delete(existing)
        try modelContext.save()
    }

    func deleteAll() async throws {
        try modelContext.delete(model: ItemEventEntity.self)
        try modelContext.save()
    }
}
