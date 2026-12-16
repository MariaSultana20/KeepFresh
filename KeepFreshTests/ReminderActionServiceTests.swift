import XCTest
@testable import KeepFresh

@MainActor
final class ReminderActionServiceTests: XCTestCase {

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private var repository: InMemoryItemRepository!
    private var events: InMemoryItemEventRepository!
    private var notifications: InMemoryNotificationService!
    private var settingsStore: InMemorySettingsStore!
    private var service: ReminderActionService!

    private func makeService(items: [Item], now: Date) {
        repository = InMemoryItemRepository(seedItems: items)
        events = InMemoryItemEventRepository()
        notifications = InMemoryNotificationService()
        var settings = AppSettings()
        settings.reminderTime = ReminderTime(hour: 8, minute: 30)
        settingsStore = InMemorySettingsStore(settings: settings)
        let calendar = calendar
        service = ReminderActionService(
            itemRepository: repository,
            consumption: ItemConsumptionService(itemRepository: repository, eventRepository: events, now: { now }),
            reminderSync: ReminderSyncService(
                itemRepository: repository, notificationService: notifications, settingsStore: settingsStore,
                calendar: { calendar }, now: { now }, debounce: .zero
            ),
            settingsStore: settingsStore,
            calendar: { calendar }, now: { now }
        )
    }

    private func milk(expiring expiry: Date) -> Item {
        Item(name: "Milk", category: "Dairy", expiryDate: expiry, reminderDaysBefore: 1)
    }

    func test_usedIt_usesTheItem_recordsHistory_andDropsItsReminder() async throws {
        let item = milk(expiring: date(12, 20))
        makeService(items: [item], now: date(12, 17, 10))

        try await service.perform(.usedIt, itemIDs: [item.id])

        let remaining = try await repository.fetchAll()
        XCTAssertTrue(remaining.isEmpty)
        let recorded = try await events.allEvents()
        XCTAssertEqual(recorded.map(\.kind), [.used])
        XCTAssertEqual(notifications.syncCallCount, 1, "Synced before returning, not debounced")
        XCTAssertEqual(notifications.scheduledIdentifiers, [])
    }

    func test_remindTomorrow_snoozesToTomorrowAtReminderTime() async throws {
        let item = milk(expiring: date(12, 20))
        makeService(items: [item], now: date(12, 17, 10))

        try await service.perform(.remindTomorrow, itemIDs: [item.id])

        let saved = try await repository.item(id: item.id)
        XCTAssertEqual(saved?.reminderSnoozedUntil, date(12, 18, 0).addingTimeInterval(8.5 * 3600))
        XCTAssertEqual(notifications.scheduledIdentifiers, ["snooze.\(item.id.uuidString).2026-12-18"])
    }

    func test_removedItem_doesNothing() async throws {
        let other = milk(expiring: date(12, 20))
        makeService(items: [other], now: date(12, 17, 10))

        try await service.perform(.usedIt, itemIDs: [UUID()])

        let remaining = try await repository.fetchAll()
        XCTAssertEqual(remaining.map(\.id), [other.id])
        let recorded = try await events.allEvents()
        XCTAssertTrue(recorded.isEmpty)
        XCTAssertEqual(notifications.syncCallCount, 0)
    }

    // MARK: Handler

    private final class FakePerformer: ReminderActionPerforming {
        struct Failure: Error {}
        var shouldFail = false
        private(set) var performed: [(ReminderAction, [UUID])] = []
        func perform(_ action: ReminderAction, itemIDs: [UUID]) async throws {
            performed.append((action, itemIDs))
            if shouldFail { throw Failure() }
        }
    }

    func test_handler_passesActionsToThePerformer_andSurvivesFailure() async {
        let handler = NotificationResponseHandler()
        let performer = FakePerformer()
        performer.shouldFail = true
        handler.actionPerformer = performer
        let id = UUID()

        await handler.perform(.remindTomorrow, itemIDs: [id])

        XCTAssertEqual(performer.performed.map(\.0), [.remindTomorrow])
        XCTAssertEqual(performer.performed.first?.1, [id])
    }

    func test_categories_itemOffersBothActions_summaryNone() {
        let categories = Dictionary(
            uniqueKeysWithValues: NotificationResponseHandler.categories.map { ($0.identifier, $0) }
        )
        XCTAssertEqual(categories[ReminderCategory.item]?.actions.map(\.identifier),
                       [ReminderAction.usedIt.rawValue, ReminderAction.remindTomorrow.rawValue])
        XCTAssertEqual(categories[ReminderCategory.summary]?.actions.count, 0)
        XCTAssertTrue(categories[ReminderCategory.item]?.actions.allSatisfy { !$0.options.contains(.foreground) } ?? false,
                      "Both run in the background")
    }
}
