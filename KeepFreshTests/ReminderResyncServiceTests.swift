import XCTest
@testable import KeepFresh

@MainActor
final class ReminderResyncServiceTests: XCTestCase {

    private func item(daysFromNow days: Int, reminderDaysBefore: Int = 1) -> Item {
        Item(
            name: "Milk", category: "Dairy",
            expiryDate: Calendar.current.date(byAdding: .day, value: days, to: Date())!,
            reminderDaysBefore: reminderDaysBefore
        )
    }

    func test_resyncAll_movesRemindersToNewTime() async throws {
        let notifications = InMemoryNotificationService()
        var milk = item(daysFromNow: 10)
        milk.notificationIdentifiers = await notifications.reschedule(for: milk)
        let repository = InMemoryItemRepository(seedItems: [milk])

        notifications.reminderTime = ReminderTime(hour: 20, minute: 30)
        let count = try await ReminderResyncService(itemRepository: repository, notificationService: notifications).resyncAll()

        XCTAssertEqual(count, 1)
        let reminder = try XCTUnwrap(notifications.scheduled.values.first)
        let components = Calendar.current.dateComponents([.hour, .minute], from: reminder.fireDate)
        XCTAssertEqual(components.hour, 20)
        XCTAssertEqual(components.minute, 30)
        XCTAssertEqual(notifications.scheduled.count, 1, "the old reminder is replaced, not duplicated")
    }

    func test_resyncAll_clearsIdentifiersOfPastReminders() async throws {
        // Expires tomorrow with a 7-day reminder: that reminder is in the past.
        var bread = item(daysFromNow: 1, reminderDaysBefore: 7)
        bread.notificationIdentifiers = ["expiry.stale"]
        let repository = InMemoryItemRepository(seedItems: [bread])

        try await ReminderResyncService(itemRepository: repository, notificationService: InMemoryNotificationService()).resyncAll()

        let saved = try await repository.item(id: bread.id)
        XCTAssertEqual(saved?.notificationIdentifiers, [])
    }

    func test_fireDate_usesMinutes() {
        let fire = NotificationScheduling.fireDate(
            for: item(daysFromNow: 10), time: ReminderTime(hour: 7, minute: 45)
        )
        let components = Calendar.current.dateComponents([.hour, .minute], from: fire!)
        XCTAssertEqual(components.hour, 7)
        XCTAssertEqual(components.minute, 45)
    }

    func test_openedItem_reminderFollowsEffectiveDate() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        var milk = item(daysFromNow: 60, reminderDaysBefore: 1)
        let sealedFire = NotificationScheduling.fireDate(for: milk, calendar: calendar)!
        let sealedID = NotificationScheduling.identifier(for: milk)

        milk.openedAt = Date()
        milk.openedShelfLifeDays = 5
        let openedFire = NotificationScheduling.fireDate(for: milk, calendar: calendar)!

        let today = calendar.startOfDay(for: Date())
        XCTAssertEqual(calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: openedFire)).day, 4)
        XCTAssertLessThan(openedFire, sealedFire)
        XCTAssertNotEqual(NotificationScheduling.identifier(for: milk), sealedID, "the reminder is replaced, not kept")
    }

    func test_openedItem_inMemoryReschedule_movesReminder() async {
        let service = InMemoryNotificationService()
        var milk = item(daysFromNow: 60)
        milk.notificationIdentifiers = await service.reschedule(for: milk)
        milk.openedAt = Date()
        milk.openedShelfLifeDays = 5
        let ids = await service.reschedule(for: milk)

        XCTAssertEqual(ids, [NotificationScheduling.identifier(for: milk)])
        let pending = await service.pendingReminders()
        XCTAssertEqual(pending.count, 1)
        XCTAssertLessThan(pending[0].fireDate, Date().addingTimeInterval(6 * 86_400))
    }
}
