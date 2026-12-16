import Foundation

/// What `ItemOpeningService.open` did, kept so the toast's Undo can put
/// the item back exactly as it was.
struct OpeningReceipt: Equatable {
    /// The item exactly as it was before it was opened.
    let original: Item
    /// The opened item's `updatedAt`; Undo compares it with the stored item
    /// to spot later edits.
    let resultingUpdatedAt: Date

    /// Toast text: "Milk marked as opened".
    var confirmationMessage: String { "\(original.name) marked as opened" }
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
/// sorting, stats and the reminder, which is rescheduled here. The chosen
/// number of days is remembered per product for next time. No UIKit, so
/// it's tested directly.
@MainActor
final class ItemOpeningService {

    private let itemRepository: ItemRepository
    private let notificationService: NotificationServiceProtocol
    private let settingsStore: SettingsStore
    private let catalog: ProductCatalog
    private let now: () -> Date

    init(
        itemRepository: ItemRepository,
        notificationService: NotificationServiceProtocol,
        settingsStore: SettingsStore,
        catalog: ProductCatalog,
        now: @escaping () -> Date = Date.init
    ) {
        self.itemRepository = itemRepository
        self.notificationService = notificationService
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

    /// Opens `item` on `date`; it then lasts `days` days (clamped to
    /// `OpenedShelfLife.range`). Opening an expired or already-opened item
    /// is allowed: the new values simply replace the old ones.
    func open(_ item: Item, days: Int, on date: Date) async throws -> OpeningReceipt {
        let days = OpenedShelfLife.clamped(days)
        var opened = item
        opened.openedAt = date
        opened.openedShelfLifeDays = days
        opened.updatedAt = now()
        try await saveRescheduling(opened, previous: item)
        rememberDays(days, for: item)
        return OpeningReceipt(original: item, resultingUpdatedAt: opened.updatedAt)
    }

    /// Toast Undo: puts the item back as it was before `open`. Refused with
    /// `.itemChanged` if it changed since.
    func undo(_ receipt: OpeningReceipt) async throws {
        guard let current = try await itemRepository.item(id: receipt.original.id),
              current.updatedAt == receipt.resultingUpdatedAt
        else { throw OpeningError.itemChanged }
        try await saveRescheduling(receipt.original, previous: current)
    }

    /// "Undo Opened" from the menu: drops the opened info so the printed
    /// date applies again. Returns the saved item.
    func clearOpened(_ item: Item) async throws -> Item {
        var sealed = item
        sealed.openedAt = nil
        sealed.openedShelfLifeDays = nil
        sealed.updatedAt = now()
        return try await saveRescheduling(sealed, previous: item)
    }

    // MARK: Private

    /// Saves `item` with a reminder for its (new) effective date, replacing
    /// `previous`'s. If the save fails, `previous`'s reminder is put back
    /// so the stored item keeps a working one.
    @discardableResult
    private func saveRescheduling(_ item: Item, previous: Item) async throws -> Item {
        var item = item
        item.notificationIdentifiers = previous.notificationIdentifiers
        item.notificationIdentifiers = await notificationService.reschedule(for: item)
        do {
            try await itemRepository.save(item)
        } catch {
            var rollback = previous
            rollback.notificationIdentifiers = item.notificationIdentifiers
            _ = await notificationService.reschedule(for: rollback)
            throw error
        }
        return item
    }

    private func rememberDays(_ days: Int, for item: Item) {
        let key = ItemNameKey.key(for: item.name)
        guard !key.isEmpty, settingsStore.settings.openedDaysByNameKey[key] != days else { return }
        settingsStore.update { $0.openedDaysByNameKey[key] = days }
    }
}
