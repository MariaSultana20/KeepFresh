import Foundation

/// One local notification the app wants pending. The planner decides the
/// whole set at once; `NotificationServiceProtocol.sync(_:)` makes the
/// notification center match it.
struct PlannedReminder: Equatable {
    /// Deterministic, so re-planning the same thing yields the same id:
    /// `expiry.<uuid>.<yyyy-MM-dd>` (the effective expiry day) or
    /// `snooze.<uuid>.<yyyy-MM-dd>` (the snooze day) or
    /// `summary.<yyyy-MM-dd>` (a daily summary's fire day).
    let id: String
    let fireDate: Date
    let title: String
    let body: String
    /// The items this reminder is about (several for a daily summary).
    let itemIDs: [UUID]
    let categoryID: String
    let threadID: String

    static let snoozePrefix = "snooze."

    /// A one-off "Remind Tomorrow" reminder rather than a regular one.
    var isSnooze: Bool { id.hasPrefix(Self.snoozePrefix) }

    /// Fingerprint of everything the user would see. Stored with the
    /// scheduled request so a later sync can tell whether it changed. Built
    /// from plain values (not `Hasher`, which is seeded per launch).
    var signature: String {
        let ids = itemIDs.map(\.uuidString).joined(separator: ",")
        return [id, String(Int(fireDate.timeIntervalSince1970)), title, body, ids, categoryID, threadID]
            .joined(separator: "|")
    }
}

/// Notification categories (the actions a reminder offers) and the thread
/// iOS groups them under.
enum ReminderCategory {
    /// A reminder about one item: tapping opens it.
    static let item = "expiry.item"
    /// A daily summary of several items: tapping opens Expiring Soon.
    static let summary = "expiry.summary"
    static let thread = "expiry"
}

/// Works out every reminder the app should have pending, from all items at
/// once. Pure: the clock, calendar and settings are passed in, so it's
/// fully unit tested.
///
/// Rules:
/// - One reminder per item, `reminderDaysBefore` days before its effective
///   expiry day (the opened use-by date when that comes first), at the
///   Reminder Time setting.
/// - A snoozed item ("Remind Tomorrow") is reminded at its snooze time
///   instead, while that is still ahead.
/// - Anything that would fire in the past is dropped (an item whose
///   reminder day has gone by gets no reminder, as before).
/// - Sorted soonest first.
struct ReminderPlanner {
    /// iOS keeps at most 64 pending notifications per app and silently
    /// drops the rest. The plan keeps the soonest regular reminders plus a
    /// few slots for "Remind Tomorrow" snoozes; later ones are added by
    /// the next sync as earlier ones fire.
    static let maxRegularReminders = 60
    static let maxSnoozedReminders = 4

    var calendar: Calendar = .current

    func plan(items: [Item], settings: AppSettings, now: Date) -> [PlannedReminder] {
        let perItem = items.compactMap { reminder(for: $0, settings: settings, now: now) }
        let snoozed = perItem.filter(\.isSnooze).sorted(by: Self.soonestFirst).prefix(Self.maxSnoozedReminders)
        var regular = perItem.filter { !$0.isSnooze }
        if settings.reminderStyle == .dailySummary {
            let itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            regular = summaries(of: regular, itemsByID: itemsByID)
        }
        let capped = regular.sorted(by: Self.soonestFirst).prefix(Self.maxRegularReminders)
        return (snoozed + capped).sorted(by: Self.soonestFirst)
    }

    private static func soonestFirst(_ lhs: PlannedReminder, _ rhs: PlannedReminder) -> Bool {
        (lhs.fireDate, lhs.id) < (rhs.fireDate, rhs.id)
    }

    // MARK: Daily summary

    /// One reminder per fire day, at the same time the per-item ones would
    /// have fired, listing the items soonest-expiring first. Snoozes stay
    /// separate: the user asked about that one item.
    private func summaries(of reminders: [PlannedReminder], itemsByID: [UUID: Item]) -> [PlannedReminder] {
        let byDay = Dictionary(grouping: reminders) { dayString($0.fireDate) }
        return byDay.map { day, dayReminders in
            let fireDate = dayReminders.map(\.fireDate).min()!
            let items = dayReminders.flatMap(\.itemIDs).compactMap { itemsByID[$0] }
                .sorted { ($0.effectiveExpiryDate(calendar: calendar), $0.name) < ($1.effectiveExpiryDate(calendar: calendar), $1.name) }
            return PlannedReminder(
                id: "summary.\(day)", fireDate: fireDate,
                title: summaryTitle(for: items, on: fireDate),
                body: summaryBody(for: items, on: fireDate),
                itemIDs: items.map(\.id), categoryID: ReminderCategory.summary, threadID: ReminderCategory.thread
            )
        }
    }

    /// "3 items expiring soon", or for one item "Milk expires tomorrow".
    func summaryTitle(for items: [Item], on fireDate: Date) -> String {
        guard items.count == 1, let item = items.first else { return "\(items.count) items expiring soon" }
        return "\(item.name) \(lowercasingFirst(expiryPhrase(for: item, on: fireDate)))"
    }

    /// "Milk (tomorrow), Yogurt (in 3 days), Bread (today) and 2 more".
    func summaryBody(for items: [Item], on fireDate: Date) -> String {
        guard items.count > 1 else { return "Open KeepFresh to use it in time." }
        let shown = items.prefix(Self.summaryNamesShown).map { "\($0.name) (\(relativeDay(for: $0, on: fireDate)))" }
        let list = shown.joined(separator: ", ")
        let hidden = items.count - shown.count
        return hidden > 0 ? "\(list) and \(hidden) more" : list
    }

    static let summaryNamesShown = 3

    /// "tomorrow", "in 3 days", "today", or "expired yesterday".
    private func relativeDay(for item: Item, on fireDate: Date) -> String {
        let phrase = expiryPhrase(for: item, on: fireDate)
        let prefix = "Expires "
        return phrase.hasPrefix(prefix) ? String(phrase.dropFirst(prefix.count)) : lowercasingFirst(phrase)
    }

    private func lowercasingFirst(_ text: String) -> String {
        text.prefix(1).lowercased() + text.dropFirst()
    }

    // MARK: Per item

    private func reminder(for item: Item, settings: AppSettings, now: Date) -> PlannedReminder? {
        if let snoozedUntil = item.reminderSnoozedUntil, snoozedUntil > now {
            return itemReminder(
                item, id: "\(PlannedReminder.snoozePrefix)\(item.id.uuidString).\(dayString(snoozedUntil))",
                fireDate: snoozedUntil
            )
        }
        guard let fireDate = NotificationScheduling.fireDate(for: item, calendar: calendar, time: settings.reminderTime),
              fireDate > now
        else { return nil }
        return itemReminder(item, id: NotificationScheduling.identifier(for: item, calendar: calendar), fireDate: fireDate)
    }

    private func itemReminder(_ item: Item, id: String, fireDate: Date) -> PlannedReminder {
        PlannedReminder(
            id: id, fireDate: fireDate,
            title: "\(item.name) is expiring soon",
            body: expiryPhrase(for: item, on: fireDate),
            itemIDs: [item.id], categoryID: ReminderCategory.item, threadID: ReminderCategory.thread
        )
    }

    /// "Expires in 3 days", counted from the day the reminder fires (not
    /// from when it was planned).
    func expiryPhrase(for item: Item, on fireDate: Date) -> String {
        ExpiryStatusCalculator.displayText(
            for: item.effectiveExpiryDate(calendar: calendar), referenceDate: fireDate,
            calendar: calendar, timeZone: calendar.timeZone
        )
    }

    private func dayString(_ date: Date) -> String {
        NotificationScheduling.dayString(date, calendar: calendar)
    }
}
