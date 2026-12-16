import XCTest
@testable import KeepFresh

final class HomeUpNextTests: XCTestCase {

    private let locale = Locale(identifier: "en_US")

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func item(_ name: String, _ month: Int, _ day: Int) -> Item {
        Item(name: name, category: "Dairy", expiryDate: date(month, day))
    }

    /// Wednesday, December 16, 2026; "expiring soon" within 3 days.
    private var stats: HomeStatsCalculator {
        HomeStatsCalculator(now: date(12, 16), calendar: calendar, policy: ExpiryPolicy(expiringSoonDays: 3))
    }

    func test_strip_countsStatusesPerDay() {
        let upNext = HomeUpNext(
            items: [item("Milk", 12, 16), item("Eggs", 12, 16), item("Ham", 12, 21), item("Old", 12, 10)],
            selectedDay: nil, stats: stats, locale: locale
        )
        XCTAssertEqual(upNext.strip.count, 7)
        XCTAssertTrue(upNext.strip[0].isToday)
        XCTAssertEqual(upNext.strip[0].health, StockHealth(expired: 0, expiringSoon: 2, good: 0))
        XCTAssertEqual(upNext.strip[5].health, StockHealth(expired: 0, expiringSoon: 0, good: 1))
        XCTAssertEqual(upNext.strip[5].mostUrgentStatus, .good)
        XCTAssertNil(upNext.strip[1].mostUrgentStatus)
        XCTAssertEqual(upNext.expiredCount, 1)
    }

    func test_noSelection_groupsNextSevenDays_andCapsRows() {
        let items = [
            item("A", 12, 16), item("B", 12, 17), item("C", 12, 17), item("D", 12, 18),
            item("E", 12, 19), item("F", 12, 22), item("Late", 12, 23), item("Old", 12, 1),
        ]
        let upNext = HomeUpNext(items: items, selectedDay: nil, stats: stats, locale: locale)
        XCTAssertEqual(upNext.groups.map(\.title), ["Today", "Tomorrow", "Fri, Dec 18", "Sat, Dec 19"])
        XCTAssertEqual(upNext.groups.flatMap(\.items).map(\.name), ["A", "B", "C", "D", "E"])
        // F is in range but over the limit; Late (Dec 23) and Old are outside.
        XCTAssertEqual(upNext.hiddenCount, 1)
    }

    func test_selectedDay_showsOnlyThatDay_uncapped() {
        let items = (1...7).map { item("Item \($0)", 12, 18) } + [item("Other", 12, 17)]
        let upNext = HomeUpNext(items: items, selectedDay: date(12, 18), stats: stats, locale: locale)
        XCTAssertEqual(upNext.groups.count, 1)
        XCTAssertEqual(upNext.groups[0].items.count, 7)
        XCTAssertEqual(upNext.hiddenCount, 0)
        XCTAssertEqual(upNext.selectedDay, calendar.startOfDay(for: date(12, 18)))
    }

    func test_emptyDay_isEmpty() {
        let upNext = HomeUpNext(items: [item("Milk", 12, 16)], selectedDay: date(12, 20), stats: stats, locale: locale)
        XCTAssertTrue(upNext.isEmpty)
    }

    func test_accessibilityLabel() {
        let upNext = HomeUpNext(items: [item("Milk", 12, 16), item("Ham", 12, 16)], selectedDay: nil, stats: stats, locale: locale)
        XCTAssertEqual(
            HomeUpNext.accessibilityLabel(for: upNext.strip[0], calendar: calendar, locale: locale),
            "Wednesday, December 16, today, 2 items, 2 expiring soon"
        )
        XCTAssertEqual(
            HomeUpNext.accessibilityLabel(for: upNext.strip[1], calendar: calendar, locale: locale),
            "Thursday, December 17, no items"
        )
    }
}
