import Foundation

/// A button on a reminder (long-press or swipe on the Lock Screen).
enum ReminderAction: String, CaseIterable, Sendable {
    /// Marks the item used, like Item Details' Used.
    case usedIt = "expiry.usedIt"
    /// Reminds again tomorrow at the reminder time.
    case remindTomorrow = "expiry.remindTomorrow"
}

/// Runs a reminder's action. These run in the background (the app may not
/// even have a window), so the work finishes with an immediate sync rather
/// than the debounced one: iOS may suspend the app as soon as the handler
/// returns.
@MainActor
protocol ReminderActionPerforming: AnyObject {
    func perform(_ action: ReminderAction, itemIDs: [UUID]) async throws
}

@MainActor
final class ReminderActionService: ReminderActionPerforming {

    private let itemRepository: ItemRepository
    private let consumption: ItemConsumptionService
    private let reminderSync: ReminderSyncService
    private let settingsStore: SettingsStore
    private let calendar: () -> Calendar
    private let now: () -> Date

    /// `itemRepository` should be the plain one (not the syncing wrapper):
    /// this service syncs once, itself, when it's done.
    init(
        itemRepository: ItemRepository,
        consumption: ItemConsumptionService,
        reminderSync: ReminderSyncService,
        settingsStore: SettingsStore,
        calendar: @escaping () -> Calendar = { .current },
        now: @escaping () -> Date = Date.init
    ) {
        self.itemRepository = itemRepository
        self.consumption = consumption
        self.reminderSync = reminderSync
        self.settingsStore = settingsStore
        self.calendar = calendar
        self.now = now
    }

    /// Items already used or deleted are skipped; if none are left there's
    /// nothing to do (the reminder was stale).
    func perform(_ action: ReminderAction, itemIDs: [UUID]) async throws {
        var items: [Item] = []
        for id in itemIDs {
            if let item = try await itemRepository.item(id: id) { items.append(item) }
        }
        guard !items.isEmpty else { return }

        switch action {
        case .usedIt:
            _ = try await consumption.consume(items, kind: .used)
        case .remindTomorrow:
            let snoozeDate = tomorrowAtReminderTime()
            for var item in items {
                item.reminderSnoozedUntil = snoozeDate
                try await itemRepository.save(item)
            }
        }
        try await reminderSync.syncNow()
    }

    /// Tomorrow (in the user's calendar) at the Settings reminder time.
    func tomorrowAtReminderTime() -> Date {
        let calendar = calendar()
        let time = settingsStore.settings.reminderTime
        let today = calendar.startOfDay(for: now())
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        return calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: tomorrow) ?? tomorrow
    }
}
