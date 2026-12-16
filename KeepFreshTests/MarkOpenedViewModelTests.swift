import XCTest
@testable import KeepFresh

final class MarkOpenedViewModelTests: XCTestCase {

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Dec 17 2026, 10:00 UTC.
    private var today: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 10))! }

    private func day(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: month == 1 ? 2027 : 2026, month: month, day: day))!
    }

    private func makeViewModel(printed: Date, suggested: Int = 5) -> MarkOpenedViewModel {
        let item = Item(name: "Milk", category: "Dairy", quantity: 1, unit: .piece,
                        expiryDate: printed, reminderDaysBefore: 1)
        return MarkOpenedViewModel(item: item, suggestedDays: suggested, today: today,
                                   calendar: calendar, locale: Locale(identifier: "en_US"))
    }

    func test_startsWithSuggestionAndToday() {
        let viewModel = makeViewModel(printed: day(1, 20))
        XCTAssertEqual(viewModel.days, 5)
        XCTAssertEqual(viewModel.daysText, "5 days")
        XCTAssertTrue(viewModel.isOpenedToday)
        XCTAssertEqual(viewModel.openedText, "Opened today")
        XCTAssertEqual(viewModel.useByText, "Use by Dec 22")
    }

    func test_suggestionIsClamped() {
        XCTAssertEqual(makeViewModel(printed: day(1, 20), suggested: 0).days, 1)
        XCTAssertEqual(makeViewModel(printed: day(1, 20), suggested: 999).days, 365)
    }

    func test_setDays_updatesUseByAndClamps() {
        var viewModel = makeViewModel(printed: day(1, 20))
        viewModel.setDays(1)
        XCTAssertEqual(viewModel.daysText, "1 day")
        XCTAssertEqual(viewModel.useByText, "Use by Dec 18")
        viewModel.setDays(-4)
        XCTAssertEqual(viewModel.days, 1)
    }

    func test_earlierDate_movesUseBy() {
        var viewModel = makeViewModel(printed: day(1, 20))
        viewModel.setOpenedDate(day(12, 14))
        XCTAssertFalse(viewModel.isOpenedToday)
        XCTAssertEqual(viewModel.openedText, "Opened Dec 14")
        XCTAssertEqual(viewModel.useByText, "Use by Dec 19")
        viewModel.resetToToday()
        XCTAssertTrue(viewModel.isOpenedToday)
    }

    func test_futureDate_snapsToToday() {
        var viewModel = makeViewModel(printed: day(1, 20))
        viewModel.setOpenedDate(day(12, 25))
        XCTAssertTrue(viewModel.isOpenedToday)
    }

    func test_printedDateFirst_isLabelled() {
        let viewModel = makeViewModel(printed: day(12, 19), suggested: 30)
        XCTAssertEqual(viewModel.useByText, "Use by Dec 19 (printed date)")
    }

    func test_openedItem_carriesChoice() {
        var viewModel = makeViewModel(printed: day(1, 20))
        viewModel.setDays(3)
        XCTAssertEqual(viewModel.openedItem.openedShelfLifeDays, 3)
        XCTAssertEqual(viewModel.openedItem.openedAt, today)
    }
}
