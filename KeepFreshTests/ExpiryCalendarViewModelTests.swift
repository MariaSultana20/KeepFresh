import XCTest
@testable import KeepFresh

@MainActor
final class ExpiryCalendarViewModelTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ month: Int, _ day: Int, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func item(_ name: String, _ month: Int, _ day: Int, year: Int = 2026) -> Item {
        Item(name: name, category: "Dairy", expiryDate: date(month, day, year: year))
    }

    /// "Today" is Wednesday, December 16, 2026; expiring soon within 3 days.
    private func makeViewModel(_ repository: ItemRepository) -> ExpiryCalendarViewModel {
        ExpiryCalendarViewModel(
            itemRepository: repository,
            expiryPolicy: { ExpiryPolicy(expiringSoonDays: 3) },
            calendar: calendar,
            now: { [self] in date(12, 16) }
        )
    }

    func test_decoration_perDay_usesMostUrgentStatusAndSize() async throws {
        let repository = InMemoryItemRepository(seedItems: [
            item("Old Milk", 12, 10),
            item("Eggs", 12, 18), item("Ham", 12, 18), item("Bread", 12, 18),
            item("Rice", 12, 30),
        ])
        let viewModel = makeViewModel(repository)
        try await viewModel.load()

        XCTAssertEqual(viewModel.decoration(for: date(12, 10)), .init(status: .expired, size: .small, count: 1))
        XCTAssertEqual(viewModel.decoration(for: date(12, 18)), .init(status: .expiringSoon, size: .large, count: 3))
        XCTAssertEqual(viewModel.decoration(for: date(12, 30)), .init(status: .good, size: .small, count: 1))
        XCTAssertNil(viewModel.decoration(for: date(12, 17)))

        // UICalendarView hands over day components, sometimes with extras.
        let components = DateComponents(era: 1, year: 2026, month: 12, day: 18)
        XCTAssertEqual(viewModel.decoration(for: components)?.count, 3)
    }

    func test_dateRange_spansOldestExpiredToAMonthPastLatest() async throws {
        let repository = InMemoryItemRepository(seedItems: [item("Old", 11, 3), item("Jam", 2, 10, year: 2027)])
        let viewModel = makeViewModel(repository)
        try await viewModel.load()

        let range = viewModel.dateRange
        XCTAssertEqual(range.start, calendar.startOfDay(for: date(11, 3)))
        // A month past Feb 10 is in March; the range ends with March.
        XCTAssertEqual(range.end, calendar.startOfDay(for: date(4, 1, year: 2027)))
    }

    func test_dateRange_withNoItems_isTodayThroughNextMonth() async throws {
        let viewModel = makeViewModel(InMemoryItemRepository())
        try await viewModel.load()

        XCTAssertEqual(viewModel.dateRange.start, calendar.startOfDay(for: date(12, 16)))
        XCTAssertEqual(viewModel.dateRange.end, calendar.startOfDay(for: date(2, 1, year: 2027)))
        XCTAssertTrue(viewModel.itemsOnSelectedDay.isEmpty)
        XCTAssertEqual(viewModel.selectedDayTitle, "Today")
    }

    func test_load_afterChange_reportsRemovedAndAddedDays() async throws {
        let ham = item("Ham", 12, 18)
        let repository = InMemoryItemRepository(seedItems: [ham])
        let viewModel = makeViewModel(repository)
        try await viewModel.load()

        try await repository.delete(id: ham.id)
        try await repository.save(item("Rice", 12, 20))
        let changed = try await viewModel.load()

        XCTAssertTrue(changed.contains(calendar.startOfDay(for: date(12, 18))))
        XCTAssertTrue(changed.contains(calendar.startOfDay(for: date(12, 20))))
        XCTAssertNil(viewModel.decoration(for: date(12, 18)))
        XCTAssertNotNil(viewModel.decoration(for: date(12, 20)))
    }

    func test_select_listsThatDaysItemsSortedByName() async throws {
        let repository = InMemoryItemRepository(seedItems: [item("Yogurt", 12, 18), item("Apple", 12, 18), item("Ham", 12, 19)])
        let viewModel = makeViewModel(repository)
        try await viewModel.load()

        viewModel.select(date(12, 18))
        XCTAssertEqual(viewModel.itemsOnSelectedDay.map(\.name), ["Apple", "Yogurt"])
        XCTAssertEqual(viewModel.selectedDayTitle, "Fri, Dec 18")
    }
}
