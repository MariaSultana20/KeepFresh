import Foundation

/// What `ItemOpeningService.open` did, kept so the toast's Undo can put
/// the item back exactly as it was.
struct OpeningReceipt: Equatable {
    /// The item exactly as it was before it was opened.
    let original: Item
    /// The original item's `updatedAt` after opening (it holds the opened
    /// info, or for a split the remaining sealed units). Undo compares it
    /// with the stored item to spot later edits.
    let resultingUpdatedAt: Date
    /// For a split, the new batch holding the one opened unit.
    let split: Split?

    struct Split: Equatable {
        let openedItemID: UUID
        let openedUpdatedAt: Date
    }

    /// The item that is now opened: the split-off unit, or the original.
    var openedItemID: UUID { split?.openedItemID ?? original.id }

    /// Toast text: "Milk marked as opened" / "Opened 1 of 6 Yogurt".
    var confirmationMessage: String {
        guard split != nil else { return "\(original.name) marked as opened" }
        return "Opened 1 of \(original.formattedQuantity) \(original.name)"
    }
}

enum OpeningError: LocalizedError, Equatable {
    /// The item was edited, used or deleted after it was opened.
    case itemChanged

    var errorDescription: String? {
        switch self {
        case .itemChanged: return "Can't undo, this item changed."
        }
    }
}

/// Marks items as opened and back. Opening keeps the printed date and adds
/// the opened day plus how many days it lasts; the effective expiry date
/// (see `ExpiryStatusCalculator.effectiveExpiry`) then drives status,
/// sorting, stats and the reminder (re-planned on save). The chosen
/// number of days is remembered per product for next time. No UIKit, so
/// it's tested directly.
@MainActor
final class ItemOpeningService {

    private let itemRepository: ItemRepository
    private let settingsStore: SettingsStore
    private let catalog: ProductCatalog
    private let now: () -> Date

    init(
        itemRepository: ItemRepository,
        settingsStore: SettingsStore,
        catalog: ProductCatalog,
        now: @escaping () -> Date = Date.init
    ) {
        self.itemRepository = itemRepository
        self.settingsStore = settingsStore
        self.catalog = catalog
        self.now = now
    }

    var shelfLife: OpenedShelfLife {
        OpenedShelfLife(rememberedDays: settingsStore.settings.openedDaysByNameKey, catalog: catalog)
    }

    func suggestedDays(for item: Item) -> Int {
        shelfLife.suggestedDays(for: item)
    }

    /// Re-reads an item, e.g. the unit a split just created.
    func item(id: UUID) async throws -> Item? {
        try await itemRepository.item(id: id)
    }

    /// Opens `item` on `date`; it then lasts `days` days (clamped to
    /// `OpenedShelfLife.range`). Opening an expired or already-opened item
    /// is allowed: the new values simply replace the old ones.
    ///
    /// With `splitOne` and an item that `canSplitOnOpening` (say 6 yogurts),
    /// one unit becomes its own opened batch and the other 5 keep the
    /// printed date and their reminder.
    func open(_ item: Item, days: Int, on date: Date, splitOne: Bool = false) async throws -> OpeningReceipt {
        let days = OpenedShelfLife.clamped(days)
        let timestamp = now()
        let receipt: OpeningReceipt
        if splitOne, item.canSplitOnOpening {
            receipt = try await openOneOf(item, days: days, on: date, timestamp: timestamp)
        } else {
            var opened = item
            opened.openedAt = date
            opened.openedShelfLifeDays = days
            opened.updatedAt = timestamp
            try await itemRepository.save(opened)
            receipt = OpeningReceipt(original: item, resultingUpdatedAt: timestamp, split: nil)
        }
        rememberDays(days, for: item)
        return receipt
    }

    /// Toast Undo: puts the item back as it was before `open`, merging a
    /// split-off unit back in. Refused with `.itemChanged` if either batch
    /// changed since.
    func undo(_ receipt: OpeningReceipt) async throws {
        guard let current = try await itemRepository.item(id: receipt.original.id),
              current.updatedAt == receipt.resultingUpdatedAt
        else { throw OpeningError.itemChanged }

        guard let split = receipt.split else {
            try await itemRepository.save(receipt.original)
            return
        }
        guard let opened = try await itemRepository.item(id: split.openedItemID),
              opened.updatedAt == split.openedUpdatedAt
        else { throw OpeningError.itemChanged }
        // Restore the full pack first: if deleting the split unit then
        // fails, the user sees one unit too many rather than one missing.
        try await itemRepository.save(receipt.original)
        try await itemRepository.delete(id: opened.id)
    }

    /// "Undo Opened" from the menu: drops the opened info so the printed
    /// date applies again. Returns the saved item.
    func clearOpened(_ item: Item) async throws -> Item {
        var sealed = item
        sealed.openedAt = nil
        sealed.openedShelfLifeDays = nil
        sealed.updatedAt = now()
        try await itemRepository.save(sealed)
        return sealed
    }

    // MARK: Private

    /// Splits one opened unit off `item` into a new batch.
    private func openOneOf(_ item: Item, days: Int, on date: Date, timestamp: Date) async throws -> OpeningReceipt {
        var opened = item
        opened.id = UUID()
        opened.quantity = 1
        opened.openedAt = date
        opened.openedShelfLifeDays = days
        opened.notificationIdentifiers = []
        opened.createdAt = timestamp
        opened.updatedAt = timestamp
        try await itemRepository.save(opened)

        var remainder = item
        remainder.quantity -= 1
        remainder.updatedAt = timestamp
        do {
            try await itemRepository.save(remainder)
        } catch {
            // Take the new unit back out so the count stays right. If that
            // fails too, the original error is still the one to report.
            try? await itemRepository.delete(id: opened.id)
            throw error
        }
        return OpeningReceipt(
            original: item, resultingUpdatedAt: timestamp,
            split: .init(openedItemID: opened.id, openedUpdatedAt: timestamp)
        )
    }

    private func rememberDays(_ days: Int, for item: Item) {
        let key = ItemNameKey.key(for: item.name)
        guard !key.isEmpty, settingsStore.settings.openedDaysByNameKey[key] != days else { return }
        settingsStore.update { $0.openedDaysByNameKey[key] = days }
    }
}
