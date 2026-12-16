import XCTest
@testable import KeepFresh

@MainActor
final class HistoryViewModelTests: XCTestCase {

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func event(
        _ name: String, _ quantity: Double = 1, _ unit: Item.Unit = .piece,
        kind: ItemEvent.Kind = .used, on date: Date, daysFromExpiry: Int = 2
    ) -> ItemEvent {
        ItemEvent(
            itemID: UUID(), itemName: name, category: "Dairy", quantity: quantity, unit: unit,
            kind: kind, date: date, statusAtEvent: .expiringSoon, daysFromExpiry: daysFromExpiry
        )
    }

    private func makeViewModel(_ events: [ItemEvent]) -> (HistoryViewModel, InMemoryItemEventRepository) {
        let repository = InMemoryItemEventRepository(seedEvents: events)
        let viewModel = HistoryViewModel(repository: repository, calendar: calendar, locale: Locale(identifier: "en_US"))
        return (viewModel, repository)
    }

    func test_load_groupsByMonthNewestFirst() async throws {
        let (viewModel, _) = makeViewModel([
            event("Bread", on: date(2026, 11, 20)),
            event("Milk", on: date(2026, 12, 14)),
            event("Eggs", on: date(2026, 12, 2)),
        ])
        try await viewModel.load()

        XCTAssertEqual(viewModel.sections.map(\.title), ["December 2026", "November 2026"])
        XCTAssertEqual(viewModel.sections[0].rows.map(\.title), ["Milk", "Eggs"])
        XCTAssertEqual(viewModel.sections[1].rows.map(\.title), ["Bread"])
    }

    func test_rowSubtitle() async throws {
        let (viewModel, _) = makeViewModel([
            event("Milk", 1, .liter, kind: .used, on: date(2026, 12, 14), daysFromExpiry: 2),
            event("Yogurt", 0.5, .kilogram, kind: .discarded, on: date(2026, 12, 13), daysFromExpiry: -3),
        ])
        try await viewModel.load()

        let rows = viewModel.sections[0].rows
        XCTAssertEqual(rows[0].subtitle, "1 L · Used · 2 days before expiry · Dec 14")
        XCTAssertEqual(rows[1].subtitle, "0.5 kg · Thrown Away · 3 days after expiry · Dec 13")
        XCTAssertEqual(rows[1].kind, .discarded)
    }

    func test_timingText() {
        XCTAssertEqual(HistoryViewModel.timingText(daysFromExpiry: 0), "on expiry day")
        XCTAssertEqual(HistoryViewModel.timingText(daysFromExpiry: 1), "1 day before expiry")
        XCTAssertEqual(HistoryViewModel.timingText(daysFromExpiry: 5), "5 days before expiry")
        XCTAssertEqual(HistoryViewModel.timingText(daysFromExpiry: -1), "1 day after expiry")
        XCTAssertEqual(HistoryViewModel.timingText(daysFromExpiry: -4), "4 days after expiry")
    }

    func test_delete_removesRowAndEmptySection() async throws {
        let bread = event("Bread", on: date(2026, 11, 20))
        let milk = event("Milk", on: date(2026, 12, 14))
        let (viewModel, repository) = makeViewModel([bread, milk])
        try await viewModel.load()

        try await viewModel.delete(id: bread.id)

        XCTAssertEqual(viewModel.sections.map(\.title), ["December 2026"])
        let remaining = try await repository.allEvents()
        XCTAssertEqual(remaining.map(\.id), [milk.id])
    }

    func test_emptyHistory() async throws {
        let (viewModel, _) = makeViewModel([])
        XCTAssertFalse(viewModel.hasLoaded)
        try await viewModel.load()
        XCTAssertTrue(viewModel.hasLoaded)
        XCTAssertTrue(viewModel.isEmpty)
    }

    func test_dayFilter_showsOnlyThatDay() async throws {
        let repository = InMemoryItemEventRepository(seedEvents: [
            event("Milk", on: date(2026, 12, 9)),
            event("Bread", kind: .discarded, on: date(2026, 12, 9)),
            event("Eggs", on: date(2026, 12, 10)),
        ])
        let viewModel = HistoryViewModel(
            repository: repository, day: date(2026, 12, 9), calendar: calendar, locale: Locale(identifier: "en_US")
        )
        try await viewModel.load()
        XCTAssertEqual(viewModel.title, "December 9")
        XCTAssertEqual(Set(viewModel.sections.flatMap(\.rows).map(\.title)), ["Milk", "Bread"])
        XCTAssertEqual(viewModel.emptyStateTitle, "Nothing marked on December 9")
        XCTAssertNil(viewModel.emptyStateMessage)
    }
}
