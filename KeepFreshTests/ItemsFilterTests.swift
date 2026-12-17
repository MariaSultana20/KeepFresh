import XCTest
@testable import KeepFresh

final class ItemsFilterTests: XCTestCase {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private let locale = Locale(identifier: "en_US")

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func item(expiring date: Date) -> Item { Item(name: "Milk", category: "Dairy", expiryDate: date) }

    private func matches(_ filter: ItemsFilter, _ expiry: Date) -> Bool {
        filter.matches(item(expiring: expiry), policy: .default, now: date(2026, 12, 16, hour: 9), calendar: calendar)
    }

    func test_status_usesPolicy() {
        XCTAssertTrue(matches(.status(.expired), date(2026, 12, 15)))
        XCTAssertTrue(matches(.status(.expiringSoon), date(2026, 12, 16)))
        XCTAssertTrue(matches(.status(.expiringSoon), date(2026, 12, 23)))
        XCTAssertTrue(matches(.status(.good), date(2026, 12, 24)))
        XCTAssertFalse(matches(.status(.good), date(2026, 12, 20)))
        let item = item(expiring: date(2026, 12, 20))
        XCTAssertTrue(ItemsFilter.status(.good).matches(item, policy: ExpiryPolicy(expiringSoonDays: 2), now: date(2026, 12, 16), calendar: calendar))
    }

    func test_day_matchesWholeDay() {
        let filter = ItemsFilter.day(date(2026, 12, 18, hour: 0))
        XCTAssertTrue(matches(filter, date(2026, 12, 18, hour: 0)))
        XCTAssertTrue(matches(filter, date(2026, 12, 18, hour: 23)))
        XCTAssertFalse(matches(filter, date(2026, 12, 19, hour: 0)))
    }

    func test_nextWeek_isTodayThroughSixDaysAhead() {
        XCTAssertFalse(matches(.nextWeek, date(2026, 12, 15, hour: 23)))
        XCTAssertTrue(matches(.nextWeek, date(2026, 12, 16, hour: 0)))
        XCTAssertTrue(matches(.nextWeek, date(2026, 12, 22, hour: 23)))
        XCTAssertFalse(matches(.nextWeek, date(2026, 12, 23, hour: 0)))
    }

    func test_chipTitles() {
        XCTAssertNil(ItemsFilter.status(.expired).chipTitle(calendar: calendar, locale: locale))
        XCTAssertEqual(ItemsFilter.day(date(2026, 12, 18)).chipTitle(calendar: calendar, locale: locale), "Dec 18")
        XCTAssertEqual(ItemsFilter.nextWeek.chipTitle(calendar: calendar, locale: locale), "Next 7 Days")
        XCTAssertEqual(ItemsFilter.day(date(2026, 12, 18)).chipAccessibilityLabel(calendar: calendar, locale: locale), "Filter: December 18")
    }

    func test_openedItem_matchesByEffectiveDate() {
        let opened = Item(name: "Milk", category: "Dairy", expiryDate: date(2027, 2, 1),
                          openedAt: date(2026, 12, 15), openedShelfLifeDays: 3)
        let now = date(2026, 12, 16, hour: 9)
        XCTAssertTrue(ItemsFilter.status(.expiringSoon).matches(opened, policy: .default, now: now, calendar: calendar))
        XCTAssertTrue(ItemsFilter.day(date(2026, 12, 18)).matches(opened, policy: .default, now: now, calendar: calendar))
        XCTAssertTrue(ItemsFilter.nextWeek.matches(opened, policy: .default, now: now, calendar: calendar))
    }
}
