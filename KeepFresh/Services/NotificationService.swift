import Foundation
import os
import UserNotifications

/// Pure identifier/fire-date derivation shared by the real and fake
/// notification services below, so "deterministic" doesn't mean
/// "implemented twice and hoped to stay in sync." Kept UIKit/UNUserNotification-
/// free in spirit (only Foundation types in its signatures) the same way
/// `ExpiryStatusCalculator` stays pure.
enum NotificationScheduling {
    /// `expiry.<itemUUID>.<expiryISODate>`, per implementation-plan.md §2 —
    /// keyed to the effective (use-by) date, so opening an item moves it —
    /// stable for a given item+expiryDate pair, so replacing or cancelling
    /// a reminder is always deterministic rather than requiring the caller
    /// to remember what it scheduled last time.
    static func identifier(for item: Item, calendar: Calendar = .current) -> String {
        "expiry.\(item.id.uuidString).\(dayString(item.effectiveExpiryDate(calendar: calendar), calendar: calendar))"
    }

    /// "2026-12-21" for the day `date` falls on in `calendar`'s time zone.
    /// Always Gregorian digits, whatever calendar the user picked, so ids
    /// stay stable.
    static func dayString(_ date: Date, calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// `reminderDaysBefore` days before the (date-only) effective expiry
    /// date (the opened use-by date when that comes first), at
    /// `time` local time (the user's Reminder Time setting, 09:00 by default).
    /// Returns nil if the arithmetic can't produce a date at all (should
    /// only happen with a pathological calendar); callers still need to
    /// separately check the result isn't already in the past.
    static func fireDate(
        for item: Item, calendar: Calendar = .current, time: ReminderTime = ReminderTime.default
    ) -> Date? {
        let startOfExpiry = calendar.startOfDay(for: item.effectiveExpiryDate(calendar: calendar))
        guard let reminderDay = calendar.date(byAdding: .day, value: -item.reminderDaysBefore, to: startOfExpiry) else {
            return nil
        }
        return calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: reminderDay)
    }
}

/// A reminder currently pending — the data behind Settings › Upcoming Reminders.
/// Deliberately doesn't carry the items' own fields (name, category, ...)
/// since the caller already has an `ItemRepository` to resolve `itemIDs`
/// against; duplicating them here would just be another place they could
/// drift out of sync with the real item.
struct ScheduledReminder: Equatable {
    let id: String
    let fireDate: Date
    /// One item, or several for a daily summary.
    let itemIDs: [UUID]
}

/// Abstraction over local notification scheduling — the seam between
/// `ReminderSyncService` (which plans every reminder at once with
/// `ReminderPlanner`) and however reminders are actually delivered,
/// mirroring how `AuthServiceProtocol` and `ItemRepository` isolate their
/// own concerns. Nothing schedules or cancels one item's reminder on its
/// own any more: every change re-plans and calls `sync(_:)`.
protocol NotificationServiceProtocol {
    /// Makes the pending reminders match `planned` exactly: removes any
    /// pending one that isn't planned, and adds each planned one that is
    /// missing or whose content changed. Unchanged ones are left alone.
    /// Asks for notification permission the first time there is anything
    /// to schedule.
    func sync(_ planned: [PlannedReminder]) async

    /// Everything currently scheduled — Upcoming Reminders reads this
    /// to show "what's coming up" without keeping its own separate,
    /// persisted notification-history log. Ordering is the caller's job.
    func pendingReminders() async -> [ScheduledReminder]

    /// Cancels every pending reminder and clears delivered ones, e.g. when
    /// the account is deleted and no item is left to remind about.
    func cancelAll()
}

/// `UNUserNotificationCenter`-backed reminders — the real, shipping
/// implementation. Requests notification permission the first time it
/// actually has something to schedule (i.e. after the first item with a
/// future reminder is saved), per implementation-plan.md's "request
/// notification permission at a contextual point (after the first item is
/// saved is preferred)" — no separate call site needed elsewhere for that.
final class LocalNotificationService: NotificationServiceProtocol {

    private let center = UNUserNotificationCenter.current()

    private func cancel(identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    func sync(_ planned: [PlannedReminder]) async {
        let pending = await center.pendingNotificationRequests()
        let plannedIDs = Set(planned.map(\.id))
        let stale = pending.map(\.identifier).filter { !plannedIDs.contains($0) }
        cancel(identifiers: stale)

        var pendingSignatures: [String: String] = [:]
        for request in pending {
            pendingSignatures[request.identifier] = request.content.userInfo[UserInfoKey.signature] as? String
        }
        let changed = planned.filter { pendingSignatures[$0.id] != $0.signature }
        guard !changed.isEmpty else { return }

        await requestAuthorizationIfNeeded()
        for reminder in changed {
            // Adding with an existing id replaces that request.
            do {
                try await center.add(request(for: reminder))
            } catch {
                // Not user-visible: the next sync (foreground, any change)
                // tries again. Logged so it can be diagnosed.
                Self.logger.error("Couldn't schedule \(reminder.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func request(for reminder: PlannedReminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.categoryIdentifier = reminder.categoryID
        content.threadIdentifier = reminder.threadID
        content.userInfo = [
            UserInfoKey.itemIDs: reminder.itemIDs.map(\.uuidString),
            UserInfoKey.signature: reminder.signature,
        ]
        // Wall-clock components in the device's time zone right now (the
        // planner used the same), not the one cached at init.
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
    }

    func pendingReminders() async -> [ScheduledReminder] {
        await center.pendingNotificationRequests().compactMap { request in
            guard let trigger = request.trigger as? UNCalendarNotificationTrigger,
                  let fireDate = trigger.nextTriggerDate()
            else { return nil }
            let itemIDs = Self.itemIDs(in: request.content.userInfo)
            guard !itemIDs.isEmpty else { return nil }
            return ScheduledReminder(id: request.identifier, fireDate: fireDate, itemIDs: itemIDs)
        }
    }

    /// The items a delivered or pending reminder is about. Reads the
    /// current key and the single `itemID` older builds wrote.
    static func itemIDs(in userInfo: [AnyHashable: Any]) -> [UUID] {
        if let strings = userInfo[UserInfoKey.itemIDs] as? [String] {
            return strings.compactMap(UUID.init(uuidString:))
        }
        if let legacy = userInfo["itemID"] as? String, let id = UUID(uuidString: legacy) {
            return [id]
        }
        return []
    }

    enum UserInfoKey {
        static let itemIDs = "itemIDs"
        static let signature = "signature"
    }

    private static let logger = Logger(subsystem: "com.maria.keepfresh", category: "Reminders")

    private func requestAuthorizationIfNeeded() async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }
}

/// In-memory fake for unit tests and previews — records what would have
/// been scheduled/cancelled without touching the real notification center
/// or ever prompting for permission, the same role `InMemoryItemRepository`
/// plays for persistence.
final class InMemoryNotificationService: NotificationServiceProtocol {
    private(set) var scheduled: [String: ScheduledReminder] = [:]
    /// What the last `sync(_:)` scheduled, by id (title, body, ...).
    private(set) var contents: [String: PlannedReminder] = [:]
    private(set) var syncCallCount = 0
    /// Ids the last `sync(_:)` added or replaced, and removed.
    private(set) var lastSyncAdded: [String] = []
    private(set) var lastSyncRemoved: [String] = []
    var scheduledIdentifiers: Set<String> { Set(scheduled.keys) }

    func sync(_ planned: [PlannedReminder]) async {
        syncCallCount += 1
        let plannedIDs = Set(planned.map(\.id))
        lastSyncRemoved = scheduled.keys.filter { !plannedIDs.contains($0) }.sorted()
        cancel(identifiers: lastSyncRemoved)
        let changed = planned.filter { contents[$0.id]?.signature != $0.signature }
        lastSyncAdded = changed.map(\.id)
        for reminder in changed {
            scheduled[reminder.id] = ScheduledReminder(id: reminder.id, fireDate: reminder.fireDate, itemIDs: reminder.itemIDs)
            contents[reminder.id] = reminder
        }
    }

    private func cancel(identifiers: [String]) {
        identifiers.forEach {
            scheduled.removeValue(forKey: $0)
            contents.removeValue(forKey: $0)
        }
    }

    func cancelAll() {
        scheduled.removeAll()
        contents.removeAll()
    }

    func pendingReminders() async -> [ScheduledReminder] {
        Array(scheduled.values)
    }

    /// Synchronously fills in the reminders `ReminderPlanner` would plan for
    /// `items` — for previews, demo runs, screenshot capture and test
    /// setup, where the Notifications screen needs content without running
    /// a sync first. Doesn't count as a sync.
    func preload(
        _ items: [Item], settings: AppSettings = AppSettings(), now: Date = Date(), calendar: Calendar = .current
    ) {
        for reminder in ReminderPlanner(calendar: calendar).plan(items: items, settings: settings, now: now) {
            scheduled[reminder.id] = ScheduledReminder(id: reminder.id, fireDate: reminder.fireDate, itemIDs: reminder.itemIDs)
            contents[reminder.id] = reminder
        }
    }
}
