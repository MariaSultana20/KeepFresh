import Foundation

/// Reschedules every item's reminder, e.g. after the Reminder Time setting
/// changes. Identifiers depend only on item + expiry date, so rescheduling
/// replaces each pending reminder in place; items are only re-saved when
/// their identifiers actually change (say, a reminder that's now in the past).
@MainActor
final class ReminderResyncService {
    private let itemRepository: ItemRepository
    private let notificationService: NotificationServiceProtocol

    init(itemRepository: ItemRepository, notificationService: NotificationServiceProtocol) {
        self.itemRepository = itemRepository
        self.notificationService = notificationService
    }

    /// Returns how many items were rescheduled. Stops early, without
    /// throwing, when the surrounding task is cancelled (a newer resync
    /// replaces it).
    @discardableResult
    func resyncAll() async throws -> Int {
        let items = try await itemRepository.fetchAll()
        var count = 0
        for var item in items {
            if Task.isCancelled { break }
            let identifiers = await notificationService.reschedule(for: item)
            if identifiers != item.notificationIdentifiers {
                item.notificationIdentifiers = identifiers
                try await itemRepository.save(item)
            }
            count += 1
        }
        return count
    }
}
