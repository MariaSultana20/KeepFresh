import SwiftData
import XCTest
@testable import KeepFresh

@MainActor
final class ItemEventRepositoryTests: XCTestCase {

    private let day: TimeInterval = 86_400
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeEvent(name: String = "Milk", daysAgo: Double, kind: ItemEvent.Kind = .used) -> ItemEvent {
        ItemEvent(
            itemID: UUID(), itemName: name, category: "Dairy", quantity: 0.5, unit: .liter,
            kind: kind, date: now.addingTimeInterval(-daysAgo * day),
            statusAtEvent: .expiringSoon, daysFromExpiry: 2
        )
    }

    private func makeSwiftDataRepository() throws -> (SwiftDataItemEventRepository, ModelContainer) {
        let container = try ModelContainer(
            for: ItemEntity.self, ItemEventEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return (SwiftDataItemEventRepository(modelContext: container.mainContext), container)
    }

    func test_swiftData_roundTripsEveryField() async throws {
        let (repository, container) = try makeSwiftDataRepository()
        let event = makeEvent(daysAgo: 1, kind: .discarded)

        try await repository.record(event)

        let events = try await repository.allEvents()
        XCTAssertEqual(events, [event])
        _ = container
    }

    func test_swiftData_filtersByIntervalAndSortsNewestFirst() async throws {
        let (repository, container) = try makeSwiftDataRepository()
        let old = makeEvent(name: "Old", daysAgo: 40)
        let recent = makeEvent(name: "Recent", daysAgo: 2)
        let newest = makeEvent(name: "Newest", daysAgo: 1)
        for event in [old, recent, newest] { try await repository.record(event) }

        let lastMonth = DateInterval(start: now.addingTimeInterval(-30 * day), end: now)
        let inMonth = try await repository.events(in: lastMonth)
        let all = try await repository.allEvents()

        XCTAssertEqual(inMonth.map(\.itemName), ["Newest", "Recent"])
        XCTAssertEqual(all.map(\.itemName), ["Newest", "Recent", "Old"])
        _ = container
    }

    func test_swiftData_deleteAndDeleteAll() async throws {
        let (repository, container) = try makeSwiftDataRepository()
        let first = makeEvent(name: "A", daysAgo: 1)
        let second = makeEvent(name: "B", daysAgo: 2)
        try await repository.record(first)
        try await repository.record(second)

        try await repository.delete(id: first.id)
        try await repository.delete(id: UUID()) // missing id: no-op
        let afterDelete = try await repository.allEvents()
        XCTAssertEqual(afterDelete, [second])

        try await repository.deleteAll()
        let afterDeleteAll = try await repository.allEvents()
        XCTAssertTrue(afterDeleteAll.isEmpty)
        _ = container
    }

    func test_inMemory_filtersByInterval() async throws {
        let repository = InMemoryItemEventRepository(seedEvents: [
            makeEvent(name: "Old", daysAgo: 40), makeEvent(name: "Recent", daysAgo: 2),
        ])
        let lastMonth = DateInterval(start: now.addingTimeInterval(-30 * day), end: now)
        let events = try await repository.events(in: lastMonth)
        XCTAssertEqual(events.map(\.itemName), ["Recent"])
    }

    func test_eventFromItem_usesCalculatorForStatusAndDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let utc = TimeZone(identifier: "UTC")!
        let item = Item(name: "Yogurt", category: "Dairy", quantity: 4, unit: .piece,
                        expiryDate: now.addingTimeInterval(-2 * day))

        let event = ItemEvent(item: item, amount: 1, kind: .discarded, date: now, calendar: calendar, timeZone: utc)

        XCTAssertEqual(event.itemID, item.id)
        XCTAssertEqual(event.quantity, 1)
        XCTAssertEqual(event.unit, .piece)
        XCTAssertEqual(event.statusAtEvent, .expired)
        XCTAssertEqual(event.daysFromExpiry, -2)
    }
}
