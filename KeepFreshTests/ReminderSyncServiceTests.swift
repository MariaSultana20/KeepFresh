import XCTest
@testable import KeepFresh

@MainActor
final class ReminderSyncServiceTests: XCTestCase {

    private func milk(daysFromNow days: Int) -> Item {
        Item(
            name: "Milk", category: "Dairy",
            expiryDate: Calendar.current.date(byAdding: .day, value: days, to: Date())!,
            reminderDaysBefore: 1
        )
    }

    private func makeService(
        items: [Item], notifications: InMemoryNotificationService, settings: AppSettings = AppSettings(),
        debounce: Duration = .milliseconds(50)
    ) -> (ReminderSyncService, InMemoryItemRepository) {
        let repository = InMemoryItemRepository(seedItems: items)
        let service = ReminderSyncService(
            itemRepository: repository, notificationService: notifications,
            settingsStore: InMemorySettingsStore(settings: settings), debounce: debounce
        )
        return (service, repository)
    }

    func test_syncNow_schedulesTheFullPlan_atTheReminderTime() async throws {
        let notifications = InMemoryNotificationService()
        var settings = AppSettings()
        settings.reminderTime = ReminderTime(hour: 20, minute: 30)
        let items = [milk(daysFromNow: 10), milk(daysFromNow: 20)]
        let (service, _) = makeService(items: items, notifications: notifications, settings: settings)

        try await service.syncNow()

        XCTAssertEqual(notifications.scheduledIdentifiers, Set(items.map { NotificationScheduling.identifier(for: $0) }))
        for reminder in notifications.scheduled.values {
            let time = Calendar.current.dateComponents([.hour, .minute], from: reminder.fireDate)
            XCTAssertEqual(time.hour, 20)
            XCTAssertEqual(time.minute, 30)
        }
    }

    func test_syncNow_dropsRemindersOfDeletedItems() async throws {
        let notifications = InMemoryNotificationService()
        let item = milk(daysFromNow: 10)
        let (service, repository) = makeService(items: [item], notifications: notifications)
        try await service.syncNow()

        try await repository.delete(id: item.id)
        try await service.syncNow()

        XCTAssertTrue(notifications.scheduledIdentifiers.isEmpty)
    }

    func test_requestSync_isDebounced() async {
        let notifications = InMemoryNotificationService()
        let (service, _) = makeService(items: [milk(daysFromNow: 10)], notifications: notifications)

        service.requestSync()
        service.requestSync()
        service.requestSync()
        await service.waitForPendingSync()

        XCTAssertEqual(notifications.syncCallCount, 1)
        XCTAssertEqual(notifications.scheduled.count, 1)
    }

    func test_requestSync_reportsFetchFailures() async {
        let service = ReminderSyncService(
            itemRepository: FailingItemRepository(), notificationService: InMemoryNotificationService(),
            settingsStore: InMemorySettingsStore(), debounce: .zero
        )
        var reported: Error?
        service.onError = { reported = $0 }

        service.requestSync()
        await service.waitForPendingSync()

        XCTAssertNotNil(reported)
    }
}

private struct FailingItemRepository: ItemRepository {
    struct Failure: Error {}
    func fetchAll() async throws -> [Item] { throw Failure() }
    func item(id: UUID) async throws -> Item? { throw Failure() }
    func save(_ item: Item) async throws { throw Failure() }
    func delete(id: UUID) async throws { throw Failure() }
    func deleteAll() async throws { throw Failure() }
}
