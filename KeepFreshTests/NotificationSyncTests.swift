import XCTest
@testable import KeepFresh

/// `sync(_:)` on the in-memory service: the real one follows the same
/// add / remove / replace rules against `UNUserNotificationCenter`.
@MainActor
final class NotificationSyncTests: XCTestCase {

    private func reminder(_ id: String, title: String = "Milk is expiring soon", in days: Double = 3) -> PlannedReminder {
        PlannedReminder(
            id: id, fireDate: Date(timeIntervalSince1970: 1_900_000_000 + days * 86_400),
            title: title, body: "Expires tomorrow", itemIDs: [UUID()],
            categoryID: ReminderCategory.item, threadID: ReminderCategory.thread
        )
    }

    func test_sync_addsPlannedReminders() async {
        let service = InMemoryNotificationService()
        let planned = [reminder("a"), reminder("b")]

        await service.sync(planned)

        XCTAssertEqual(service.scheduledIdentifiers, ["a", "b"])
        XCTAssertEqual(Set(service.lastSyncAdded), ["a", "b"])
        let pending = await service.pendingReminders()
        XCTAssertEqual(Set(pending.map(\.itemIDs)), Set(planned.map(\.itemIDs)))
    }

    func test_sync_removesWhatIsNoLongerPlanned() async {
        let service = InMemoryNotificationService()
        await service.sync([reminder("a"), reminder("b")])

        await service.sync([reminder("b")])

        XCTAssertEqual(service.scheduledIdentifiers, ["b"])
        XCTAssertEqual(service.lastSyncRemoved, ["a"])
    }

    func test_sync_leavesUnchangedAlone_andReplacesChanged() async {
        let service = InMemoryNotificationService()
        let a = reminder("a")
        let b = reminder("b")
        await service.sync([a, b])

        let renamedB = PlannedReminder(
            id: b.id, fireDate: b.fireDate, title: "Oat Milk is expiring soon", body: b.body,
            itemIDs: b.itemIDs, categoryID: b.categoryID, threadID: b.threadID
        )
        await service.sync([a, renamedB])

        XCTAssertEqual(service.lastSyncAdded, ["b"])
        XCTAssertEqual(service.lastSyncRemoved, [])
        XCTAssertEqual(service.contents["b"]?.title, "Oat Milk is expiring soon")
    }

    func test_sync_emptyPlan_clearsEverything() async {
        let service = InMemoryNotificationService()
        await service.sync([reminder("a")])
        await service.sync([])
        XCTAssertTrue(service.scheduledIdentifiers.isEmpty)
    }

    func test_itemIDs_readsCurrentAndLegacyUserInfo() {
        let id = UUID()
        XCTAssertEqual(LocalNotificationService.itemIDs(in: ["itemIDs": [id.uuidString]]), [id])
        XCTAssertEqual(LocalNotificationService.itemIDs(in: ["itemID": id.uuidString]), [id])
        XCTAssertEqual(LocalNotificationService.itemIDs(in: [:]), [])
    }

    // MARK: Scheduling rules

    private func item(daysFromNow days: Int, reminderDaysBefore: Int = 1) -> Item {
        Item(
            name: "Milk", category: "Dairy",
            expiryDate: Calendar.current.date(byAdding: .day, value: days, to: Date())!,
            reminderDaysBefore: reminderDaysBefore
        )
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
}
