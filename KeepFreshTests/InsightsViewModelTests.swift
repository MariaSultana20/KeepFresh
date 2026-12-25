import XCTest
@testable import KeepFresh

@MainActor
final class InsightsViewModelTests: XCTestCase {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Dec 16, 2026, noon UTC.
    private lazy var now = date(2026, 12, 16)

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func event(
        _ kind: ItemEvent.Kind, _ name: String = "Milk", on date: Date, daysFromExpiry: Int = 1
    ) -> ItemEvent {
        ItemEvent(
            itemID: UUID(), itemName: name, category: "Dairy", quantity: 1, unit: .piece,
            kind: kind, date: date, statusAtEvent: daysFromExpiry < 0 ? .expired : .expiringSoon,
            daysFromExpiry: daysFromExpiry
        )
    }

    private func makeViewModel(_ events: [ItemEvent]) async throws -> InsightsViewModel {
        let now = now
        let viewModel = InsightsViewModel(
            repository: InMemoryItemEventRepository(seedEvents: events),
            calendar: calendar, locale: Locale(identifier: "en_US"), now: { now }
        )
        try await viewModel.load()
        return viewModel
    }

    func test_monthSwitch_isBoundedByFirstEventAndCurrentMonth() async throws {
        let viewModel = try await makeViewModel([
            event(.used, on: date(2026, 12, 2)),
            event(.used, on: date(2026, 10, 20)),
        ])
        XCTAssertEqual(viewModel.monthTitle, "December 2026")
        XCTAssertFalse(viewModel.canGoForward)
        XCTAssertTrue(viewModel.canGoBack)

        viewModel.showNextMonth()
        XCTAssertEqual(viewModel.monthTitle, "December 2026")

        viewModel.showPreviousMonth()
        viewModel.showPreviousMonth()
        XCTAssertEqual(viewModel.monthTitle, "October 2026")
        XCTAssertFalse(viewModel.canGoBack)
        viewModel.showPreviousMonth()
        XCTAssertEqual(viewModel.monthTitle, "October 2026")
        XCTAssertTrue(viewModel.canGoForward)
    }

    func test_noEvents_cannotSwitchAndWholeScreenIsEmpty() async throws {
        let viewModel = try await makeViewModel([])
        XCTAssertFalse(viewModel.canGoBack)
        XCTAssertFalse(viewModel.canGoForward)
        XCTAssertTrue(viewModel.isMonthEmpty)
        XCTAssertEqual(viewModel.emptyTitle, "No activity in December")
    }

    func test_monthWithOnlyUses_isEmptyPerSectionNotWholeScreen() async throws {
        let viewModel = try await makeViewModel([event(.used, on: date(2026, 12, 5))])
        XCTAssertFalse(viewModel.isMonthEmpty)
        XCTAssertFalse(viewModel.hasDiscards)
        XCTAssertEqual(viewModel.noDiscardsText, "Nothing thrown away in December.")
        XCTAssertFalse(viewModel.showsReminderHint)
    }

    func test_earlierMonthWithoutEvents_isWholeScreenEmpty() async throws {
        let viewModel = try await makeViewModel([
            event(.used, on: date(2026, 12, 5)),
            event(.used, on: date(2026, 10, 5)),
        ])
        viewModel.showPreviousMonth()
        XCTAssertEqual(viewModel.monthTitle, "November 2026")
        XCTAssertTrue(viewModel.isMonthEmpty)
        XCTAssertEqual(viewModel.emptyTitle, "No activity in November")
    }

    func test_reminderHint_appearsOnlyWhenMostDiscardsAreLate() async throws {
        let late = try await makeViewModel([
            event(.discarded, on: date(2026, 12, 3), daysFromExpiry: -1),
            event(.discarded, on: date(2026, 12, 4), daysFromExpiry: -5),
            event(.discarded, on: date(2026, 12, 5), daysFromExpiry: 0),
        ])
        XCTAssertTrue(late.showsReminderHint)

        // Exactly half late is not "most".
        let half = try await makeViewModel([
            event(.discarded, on: date(2026, 12, 3), daysFromExpiry: -1),
            event(.discarded, on: date(2026, 12, 5), daysFromExpiry: 0),
        ])
        XCTAssertFalse(half.showsReminderHint)
    }

    func test_mostWasted_needsTwoDiscardsAndWordsTheHint() async throws {
        let once = try await makeViewModel([event(.discarded, "Bread", on: date(2026, 12, 3))])
        XCTAssertTrue(once.mostWasted.isEmpty)
        XCTAssertNil(once.mostWastedHint)

        let twice = try await makeViewModel([
            event(.discarded, "Bread", on: date(2026, 12, 3)),
            event(.discarded, "bread ", on: date(2026, 11, 20)),
            event(.discarded, "Milk", on: date(2026, 12, 1)),
        ])
        XCTAssertEqual(twice.mostWasted.map(\.count), [2])
        XCTAssertEqual(twice.mostWastedHint, "Consider buying less bread.")
    }

    func test_reload_clampsMonthWhenOlderEventsAreDeleted() async throws {
        let old = event(.used, on: date(2026, 10, 5))
        let repository = InMemoryItemEventRepository(seedEvents: [event(.used, on: date(2026, 12, 5)), old])
        let now = now
        let viewModel = InsightsViewModel(
            repository: repository, calendar: calendar, locale: Locale(identifier: "en_US"), now: { now }
        )
        try await viewModel.load()
        viewModel.showPreviousMonth()
        viewModel.showPreviousMonth()
        XCTAssertEqual(viewModel.monthTitle, "October 2026")

        try await repository.delete(id: old.id)
        try await viewModel.load()
        XCTAssertEqual(viewModel.monthTitle, "December 2026")
    }

    func test_applyEvents_showsThemWithoutFetchingAndClampsTheMonth() {
        let now = now
        let viewModel = InsightsViewModel(
            repository: InMemoryItemEventRepository(), calendar: calendar,
            locale: Locale(identifier: "en_US"), now: { now }
        )
        XCTAssertFalse(viewModel.hasLoaded)

        let old = event(.used, on: date(2026, 10, 5))
        viewModel.apply(events: [event(.discarded, on: date(2026, 12, 5)), old])
        XCTAssertTrue(viewModel.hasLoaded)
        XCTAssertEqual(viewModel.progress.discarded, 1)
        viewModel.showPreviousMonth()
        viewModel.showPreviousMonth()
        XCTAssertEqual(viewModel.monthTitle, "October 2026")

        viewModel.apply(events: [event(.used, on: date(2026, 12, 5))])
        XCTAssertEqual(viewModel.monthTitle, "December 2026")
        XCTAssertFalse(viewModel.canGoBack)

        viewModel.apply(events: [])
        XCTAssertTrue(viewModel.isMonthEmpty)
        XCTAssertEqual(viewModel.monthTitle, "December 2026")
    }
}
