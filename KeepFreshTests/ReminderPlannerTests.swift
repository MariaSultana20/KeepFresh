import XCTest
@testable import KeepFresh

final class ReminderPlannerTests: XCTestCase {

    private func calendar(_ zone: String = "UTC") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, year: Int = 2026, in zone: String = "UTC") -> Date {
        calendar(zone).date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func item(_ name: String, expiring expiry: Date, daysBefore: Int = 2) -> Item {
        Item(name: name, category: "Dairy", expiryDate: expiry, reminderDaysBefore: daysBefore)
    }


    private func plan(_ items: [Item], now: Date, settings: AppSettings = AppSettings(), zone: String = "UTC") -> [PlannedReminder] {
        ReminderPlanner(calendar: calendar(zone)).plan(items: items, settings: settings, now: now)
    }

    func test_perItem_firesDaysBeforeAtReminderTime() {
        let milk = item("Milk", expiring: date(12, 24, 15), daysBefore: 3)
        var settings = AppSettings()
        settings.reminderTime = ReminderTime(hour: 8, minute: 30)

        let planned = plan([milk], now: date(12, 17, 10), settings: settings)

        XCTAssertEqual(planned.count, 1)
        let reminder = planned[0]
        XCTAssertEqual(reminder.id, "expiry.\(milk.id.uuidString).2026-12-24")
        XCTAssertEqual(reminder.fireDate, date(12, 21, 8, 30))
        XCTAssertEqual(reminder.title, "Milk is expiring soon")
        XCTAssertEqual(reminder.body, "Expires in 3 days", "Counted from the day it fires")
        XCTAssertEqual(reminder.itemIDs, [milk.id])
        XCTAssertEqual(reminder.categoryID, ReminderCategory.item)
        XCTAssertEqual(reminder.threadID, "expiry")
    }

    func test_reminderDayAlreadyPast_isDropped() {
        let milk = item("Milk", expiring: date(12, 18), daysBefore: 3) // would fire Dec 15
        XCTAssertEqual(plan([milk], now: date(12, 17, 10)), [])
    }

    func test_reminderLaterToday_isKept_earlierToday_isDropped() {
        let milk = item("Milk", expiring: date(12, 17), daysBefore: 0) // fires Dec 17 09:00
        XCTAssertEqual(plan([milk], now: date(12, 17, 8)).first?.body, "Expires today")
        XCTAssertEqual(plan([milk], now: date(12, 17, 10)), [])
    }

    func test_openedItem_usesEffectiveDate() {
        var jam = item("Jam", expiring: date(3, 1, year: 2027), daysBefore: 1)
        jam.openedAt = date(12, 16, 20)
        jam.openedShelfLifeDays = 5 // use by Dec 21

        let reminder = plan([jam], now: date(12, 17))[0]

        XCTAssertEqual(reminder.id, "expiry.\(jam.id.uuidString).2026-12-21")
        XCTAssertEqual(reminder.fireDate, date(12, 20, 9))
        XCTAssertEqual(reminder.body, "Expires tomorrow")
    }

    func test_snooze_replacesTheReminder_untilItPasses() {
        var milk = item("Milk", expiring: date(12, 20), daysBefore: 1)
        milk.reminderSnoozedUntil = date(12, 18, 9)

        let snoozed = plan([milk], now: date(12, 17, 10))
        XCTAssertEqual(snoozed.map(\.id), ["snooze.\(milk.id.uuidString).2026-12-18"])
        XCTAssertEqual(snoozed.first?.fireDate, date(12, 18, 9))
        XCTAssertEqual(snoozed.first?.body, "Expires in 2 days")

        // Once the snooze has fired, the normal rule applies again.
        let after = plan([milk], now: date(12, 18, 10))
        XCTAssertEqual(after.map(\.id), [NotificationScheduling.identifier(for: milk, calendar: calendar())])
    }

    func test_cap_keepsTheSoonest60_plusUpTo4Snoozes() {
        let now = date(1, 1, 10)
        // 70 items, one reminder a day from Jan 2 on.
        let regular = (0..<70).map { offset in
            item("Item \(offset)", expiring: date(1, 3).addingTimeInterval(Double(offset) * 86_400), daysBefore: 1)
        }
        // 6 snoozed items, all far out so only the snooze matters.
        let snoozed = (0..<6).map { offset -> Item in
            var snoozedItem = item("Snoozed \(offset)", expiring: date(6, 1), daysBefore: 1)
            snoozedItem.reminderSnoozedUntil = date(1, 2, 9).addingTimeInterval(Double(offset) * 60)
            return snoozedItem
        }

        let planned = plan(regular + snoozed, now: now)

        XCTAssertEqual(planned.count, 64, "iOS keeps at most 64 pending")
        XCTAssertEqual(planned.filter(\.isSnooze).count, 4)
        let kept = planned.filter { !$0.isSnooze }
        XCTAssertEqual(kept.count, 60)
        XCTAssertEqual(kept.last?.itemIDs, [regular[59].id], "the soonest 60 are kept, the rest wait")
        XCTAssertEqual(planned.map(\.fireDate), planned.map(\.fireDate).sorted())
    }

    func test_sortedSoonestFirst() {
        let later = item("Later", expiring: date(12, 30))
        let sooner = item("Sooner", expiring: date(12, 25))
        XCTAssertEqual(plan([later, sooner], now: date(12, 17)).map(\.title), ["Sooner is expiring soon", "Later is expiring soon"])
    }

    func test_dst_keepsTheLocalReminderTime() {
        // US clocks spring forward on Mar 14, 2027.
        let zone = "America/New_York"
        let milk = item("Milk", expiring: date(3, 16, 12, year: 2027, in: zone), daysBefore: 3)
        let reminder = plan([milk], now: date(3, 1, year: 2027, in: zone), zone: zone)[0]
        XCTAssertEqual(reminder.fireDate, date(3, 13, 9, year: 2027, in: zone))
        XCTAssertEqual(reminder.id, "expiry.\(milk.id.uuidString).2027-03-16")
    }

    func test_signature_changesWithVisibleContent() {
        let milk = item("Milk", expiring: date(12, 24))
        let original = plan([milk], now: date(12, 17))[0]
        var renamed = milk
        renamed.name = "Oat Milk"
        XCTAssertEqual(original.signature, plan([milk], now: date(12, 17))[0].signature)
        XCTAssertNotEqual(original.signature, plan([renamed], now: date(12, 17))[0].signature)
    }

    // MARK: Daily summary

    private var summarySettings: AppSettings {
        var settings = AppSettings()
        settings.reminderStyle = .dailySummary
        return settings
    }

    func test_dailySummary_groupsRemindersByFireDay() {
        // Milk and Yogurt both remind on Dec 20; Bread on Dec 22.
        let yogurt = item("Yogurt", expiring: date(12, 23), daysBefore: 3)
        let milk = item("Milk", expiring: date(12, 21), daysBefore: 1)
        let bread = item("Bread", expiring: date(12, 24), daysBefore: 2)

        let planned = plan([yogurt, bread, milk], now: date(12, 17), settings: summarySettings)

        XCTAssertEqual(planned.map(\.id), ["summary.2026-12-20", "summary.2026-12-22"])
        let first = planned[0]
        XCTAssertEqual(first.fireDate, date(12, 20, 9))
        XCTAssertEqual(first.itemIDs, [milk.id, yogurt.id], "Soonest expiry first")
        XCTAssertEqual(first.categoryID, ReminderCategory.summary)
        XCTAssertEqual(first.threadID, "expiry")
        XCTAssertEqual(first.title, "2 items expiring soon")
        XCTAssertEqual(first.body, "Milk (tomorrow), Yogurt (in 3 days)")
    }

    func test_dailySummary_singleItem_namesIt() {
        let milk = item("Milk", expiring: date(12, 21), daysBefore: 1)

        let reminder = plan([milk], now: date(12, 17), settings: summarySettings)[0]

        XCTAssertEqual(reminder.id, "summary.2026-12-20")
        XCTAssertEqual(reminder.title, "Milk expires tomorrow")
        XCTAssertEqual(reminder.itemIDs, [milk.id])
    }

    func test_dailySummary_listsThreeNames_thenCountsTheRest() {
        let items = [
            item("Apples", expiring: date(12, 22), daysBefore: 2),
            item("Bread", expiring: date(12, 20), daysBefore: 0),
            item("Cheese", expiring: date(12, 21), daysBefore: 1),
            item("Dates", expiring: date(12, 23), daysBefore: 3),
            item("Eggs", expiring: date(12, 23), daysBefore: 3),
        ]

        let reminder = plan(items, now: date(12, 17), settings: summarySettings)[0]

        XCTAssertEqual(reminder.title, "5 items expiring soon")
        XCTAssertEqual(reminder.body, "Bread (today), Cheese (tomorrow), Apples (in 2 days) and 2 more")
    }

    func test_dailySummary_sameExpiry_sortsByName() {
        let zucchini = item("Zucchini", expiring: date(12, 22))
        let apples = item("Apples", expiring: date(12, 22))

        let reminder = plan([zucchini, apples], now: date(12, 17), settings: summarySettings)[0]

        XCTAssertEqual(reminder.itemIDs, [apples.id, zucchini.id])
    }

    func test_dailySummary_keepsSnoozesPerItem() {
        var milk = item("Milk", expiring: date(12, 21), daysBefore: 1)
        milk.reminderSnoozedUntil = date(12, 18, 9)
        let bread = item("Bread", expiring: date(12, 20), daysBefore: 2)

        let planned = plan([milk, bread], now: date(12, 17, 10), settings: summarySettings)

        XCTAssertEqual(planned.map(\.id), ["snooze.\(milk.id.uuidString).2026-12-18", "summary.2026-12-18"])
        XCTAssertEqual(planned[0].categoryID, ReminderCategory.item)
        XCTAssertEqual(planned[1].itemIDs, [bread.id])
    }

    func test_dailySummary_capCountsSummaries() {
        // 70 items, one reminder day each: 70 summaries, capped to 60.
        let items = (0..<70).map { offset in
            item("Item \(offset)", expiring: date(12, 20).addingTimeInterval(Double(offset) * 86_400), daysBefore: 0)
        }

        let planned = plan(items, now: date(12, 17), settings: summarySettings)

        XCTAssertEqual(planned.count, ReminderPlanner.maxRegularReminders)
        XCTAssertEqual(planned.first?.id, "summary.2026-12-20")
    }
}
