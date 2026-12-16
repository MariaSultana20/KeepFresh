import Foundation

/// What a Used / Thrown Away action changed, kept so Undo can put it back.
struct ConsumptionReceipt: Equatable {

    struct Entry: Equatable {
        /// The item exactly as it was before the action.
        let original: Item
        let amount: Double
        let eventID: UUID
        /// The reduced item's `updatedAt`, or nil when the item was removed.
        /// Undo compares it with the stored item to spot later edits.
        let resultingUpdatedAt: Date?

        var removedItem: Bool { resultingUpdatedAt == nil }
    }

    let kind: ItemEvent.Kind
    let entries: [Entry]
}

extension ConsumptionReceipt {
    /// Toast text: "Milk marked as used", "2 pcs of Eggs thrown away",
    /// "3 items marked as used".
    var confirmationMessage: String {
        let verb = kind == .used ? "marked as used" : "thrown away"
        guard entries.count == 1, let entry = entries.first else {
            return "\(entries.count) items \(verb)"
        }
        let name = entry.original.name
        if entry.removedItem {
            return "\(name) \(verb)"
        }
        return "\(Item.formatQuantity(entry.amount)) \(entry.original.unit.displayName) of \(name) \(verb)"
    }
}

enum ConsumptionError: LocalizedError, Equatable {
    case invalidAmount
    /// The item was edited, used again or deleted after the action.
    case itemChanged

    var errorDescription: String? {
        switch self {
        case .invalidAmount: return "Enter an amount greater than zero."
        case .itemChanged: return "Can't undo, this item changed."
        }
    }
}

/// Marks items as Used or Thrown Away: records the history event and lowers
/// or removes the item, as one step that either fully happens or doesn't.
/// No UIKit, so it's tested directly.
@MainActor
final class ItemConsumptionService {

    /// Amounts within this of the full quantity count as "all of it", so
    /// 0.3 + 0.7 L doesn't leave 0.0000001 L behind.
    static let wholeAmountTolerance = 0.0001

    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    private let notificationService: NotificationServiceProtocol
    private let expiryPolicy: ExpiryPolicyProvider
    private let now: () -> Date

    init(
        itemRepository: ItemRepository,
        eventRepository: ItemEventRepository,
        notificationService: NotificationServiceProtocol,
        expiryPolicy: @escaping ExpiryPolicyProvider = { .default },
        now: @escaping () -> Date = Date.init
    ) {
        self.itemRepository = itemRepository
        self.eventRepository = eventRepository
        self.notificationService = notificationService
        self.expiryPolicy = expiryPolicy
        self.now = now
    }

    static func isWholeAmount(_ amount: Double, of item: Item) -> Bool {
        amount >= item.quantity - wholeAmountTolerance
    }

    /// Uses or throws away `amount` of `item` (the whole item when `amount`
    /// is nil or covers the full quantity).
    func consume(_ item: Item, amount: Double? = nil, kind: ItemEvent.Kind) async throws -> ConsumptionReceipt {
        let entry = try await consumeOne(item, amount: amount ?? item.quantity, kind: kind)
        return ConsumptionReceipt(kind: kind, entries: [entry])
    }

    /// Uses or throws away all of each item, for selection mode. If any one
    /// fails, the ones already done are put back and the error is thrown.
    func consume(_ items: [Item], kind: ItemEvent.Kind) async throws -> ConsumptionReceipt {
        var done: [ConsumptionReceipt.Entry] = []
        do {
            for item in items {
                done.append(try await consumeOne(item, amount: item.quantity, kind: kind))
            }
        } catch {
            try? await restore(done)
            throw error
        }
        return ConsumptionReceipt(kind: kind, entries: done)
    }

    /// Puts every item back as it was and removes the history events.
    /// Refused with `.itemChanged` if any item changed since.
    func undo(_ receipt: ConsumptionReceipt) async throws {
        for entry in receipt.entries {
            let current = try await itemRepository.item(id: entry.original.id)
            if entry.removedItem {
                guard current == nil else { throw ConsumptionError.itemChanged }
            } else {
                guard let current, current.updatedAt == entry.resultingUpdatedAt else {
                    throw ConsumptionError.itemChanged
                }
            }
        }
        try await restore(receipt.entries)
    }

    // MARK: Private

    private func consumeOne(_ item: Item, amount: Double, kind: ItemEvent.Kind) async throws -> ConsumptionReceipt.Entry {
        guard amount > 0, amount.isFinite else { throw ConsumptionError.invalidAmount }
        let date = now()
        let isWhole = Self.isWholeAmount(amount, of: item)
        let event = ItemEvent(
            item: item, amount: isWhole ? item.quantity : amount, kind: kind, date: date, policy: expiryPolicy()
        )

        // Change the item first, then write history. If the history write
        // fails, the item change is rolled back so nothing is half done.
        let resultingUpdatedAt: Date?
        if isWhole {
            try await itemRepository.delete(id: item.id)
            resultingUpdatedAt = nil
        } else {
            var reduced = item
            reduced.quantity = item.quantity - amount
            reduced.updatedAt = date
            try await itemRepository.save(reduced)
            resultingUpdatedAt = date
        }

        do {
            try await eventRepository.record(event)
        } catch {
            try? await itemRepository.save(item)
            throw error
        }

        // Reminders go only once the item is really gone.
        if isWhole {
            notificationService.cancel(identifiers: item.notificationIdentifiers)
        }
        return ConsumptionReceipt.Entry(
            original: item, amount: event.quantity, eventID: event.id, resultingUpdatedAt: resultingUpdatedAt
        )
    }

    private func restore(_ entries: [ConsumptionReceipt.Entry]) async throws {
        for entry in entries {
            var original = entry.original
            if entry.removedItem {
                // Same id and expiry, so the reminder comes back with the
                // same deterministic identifier.
                original.notificationIdentifiers = await notificationService.reschedule(for: original)
            }
            try await itemRepository.save(original)
            try await eventRepository.delete(id: entry.eventID)
        }
    }
}
