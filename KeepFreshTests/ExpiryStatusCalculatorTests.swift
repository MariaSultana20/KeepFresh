import XCTest
@testable import KeepFresh

/// Boundary coverage for `ExpiryStatusCalculator`, matching the acceptance
/// checklist in implementation-plan.md §9: yesterday (Expired), today
/// (Expiring Soon), +7 days (Expiring Soon), +8 days (Good), and a
/// daylight-saving transition.
final class ExpiryStatusCalculatorTests: XCTestCase {

    private let utc = TimeZone(identifier: "UTC")!
    private lazy var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.timeZone = utc
        return calendar.date(from: components)!
    }

    // MARK: - status(for:)

    func test_yesterday_isExpired() {
        let reference = date(2026, 1, 10)
        let status = ExpiryStatusCalculator.status(for: date(2026, 1, 9), referenceDate: reference, calendar: calendar, timeZone: utc)
        XCTAssertEqual(status, .expired)
    }

    func test_today_isExpiringSoon() {
        let reference = date(2026, 1, 10)
        let status = ExpiryStatusCalculator.status(for: reference, referenceDate: reference, calendar: calendar, timeZone: utc)
        XCTAssertEqual(status, .expiringSoon)
    }

    func test_sevenDaysAhead_isExpiringSoon() {
        let reference = date(2026, 1, 10)
        let status = ExpiryStatusCalculator.status(for: date(2026, 1, 17), referenceDate: reference, calendar: calendar, timeZone: utc)
        XCTAssertEqual(status, .expiringSoon)
    }

    func test_eightDaysAhead_isGood() {
        let reference = date(2026, 1, 10)
        let status = ExpiryStatusCalculator.status(for: date(2026, 1, 18), referenceDate: reference, calendar: calendar, timeZone: utc)
        XCTAssertEqual(status, .good)
    }

    func test_customPolicy_movesTheBoundary() {
        let reference = date(2026, 1, 10)
        let threeDays = ExpiryPolicy(expiringSoonDays: 3)
        XCTAssertEqual(
            ExpiryStatusCalculator.status(for: date(2026, 1, 13), referenceDate: reference, policy: threeDays, calendar: calendar, timeZone: utc),
            .expiringSoon
        )
        XCTAssertEqual(
            ExpiryStatusCalculator.status(for: date(2026, 1, 14), referenceDate: reference, policy: threeDays, calendar: calendar, timeZone: utc),
            .good
        )
    }

    func test_itemStatus_usesPolicy() {
        let item = Item(name: "Milk", category: "Dairy", expiryDate: Date().addingTimeInterval(10 * 86_400))
        XCTAssertEqual(item.status(), .good)
        XCTAssertEqual(item.status(policy: ExpiryPolicy(expiringSoonDays: 14)), .expiringSoon)
    }

    /// A reference time late in the day must not "eat" a day — status is
    /// computed start-of-day to start-of-day, per the spec's "expiry dates
    /// are date-only values" rule.
    func test_lateReferenceTime_doesNotShiftTheBoundary() {
        let reference = date(2026, 1, 10, hour: 23)
        let status = ExpiryStatusCalculator.status(for: date(2026, 1, 17), referenceDate: reference, calendar: calendar, timeZone: utc)
        XCTAssertEqual(status, .expiringSoon)
    }

    // MARK: - Daylight saving transition

    /// US spring-forward 2026-03-08 in America/New_York (clocks jump 2am ->
    /// 3am, a 23-hour wall-clock day). The day-count must still read
    /// exactly 1, not be thrown off by the missing hour.
    func test_daylightSavingSpringForward_doesNotSkipADay() {
        var newYorkCalendar = Calendar(identifier: .gregorian)
        let newYork = TimeZone(identifier: "America/New_York")!
        newYorkCalendar.timeZone = newYork

        func newYorkDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
            var components = DateComponents()
            components.year = year
            components.month = month
            components.day = day
            components.hour = 12
            components.timeZone = newYork
            return newYorkCalendar.date(from: components)!
        }

        let reference = newYorkDate(2026, 3, 7)
        let expiry = newYorkDate(2026, 3, 8)
        let days = ExpiryStatusCalculator.daysUntilExpiry(from: expiry, referenceDate: reference, calendar: newYorkCalendar, timeZone: newYork)
        XCTAssertEqual(days, 1)
    }

    // MARK: - displayText(for:)

    func test_displayText_today() {
        let reference = date(2026, 1, 10)
        XCTAssertEqual(
            ExpiryStatusCalculator.displayText(for: reference, referenceDate: reference, calendar: calendar, timeZone: utc),
            "Expires today"
        )
    }

    func test_displayText_tomorrow() {
        let reference = date(2026, 1, 10)
        XCTAssertEqual(
            ExpiryStatusCalculator.displayText(for: date(2026, 1, 11), referenceDate: reference, calendar: calendar, timeZone: utc),
            "Expires tomorrow"
        )
    }

    func test_displayText_futureDays() {
        let reference = date(2026, 1, 10)
        XCTAssertEqual(
            ExpiryStatusCalculator.displayText(for: date(2026, 1, 14), referenceDate: reference, calendar: calendar, timeZone: utc),
            "Expires in 4 days"
        )
    }

    func test_displayText_yesterday() {
        let reference = date(2026, 1, 10)
        XCTAssertEqual(
            ExpiryStatusCalculator.displayText(for: date(2026, 1, 9), referenceDate: reference, calendar: calendar, timeZone: utc),
            "Expired yesterday"
        )
    }

    func test_displayText_pastDays() {
        let reference = date(2026, 1, 10)
        XCTAssertEqual(
            ExpiryStatusCalculator.displayText(for: date(2026, 1, 8), referenceDate: reference, calendar: calendar, timeZone: utc),
            "Expired 2 days ago"
        )
    }

    // MARK: - effectiveExpiry (opened items)

    func test_effectiveExpiry_notOpened_isPrinted() {
        let printed = date(2026, 3, 1)
        XCTAssertEqual(ExpiryStatusCalculator.effectiveExpiry(printed: printed, openedAt: nil, shelfLifeDays: 5, calendar: calendar), printed)
        XCTAssertEqual(ExpiryStatusCalculator.effectiveExpiry(printed: printed, openedAt: date(2026, 1, 1), shelfLifeDays: nil, calendar: calendar), printed)
    }

    func test_effectiveExpiry_openedLimitBeforePrinted_usesOpenedLimit() {
        // Opened Dec 16 mid-afternoon, 5 days → use by Dec 21 (start of day).
        let effective = ExpiryStatusCalculator.effectiveExpiry(
            printed: date(2027, 1, 20), openedAt: date(2026, 12, 16, hour: 15), shelfLifeDays: 5, calendar: calendar
        )
        XCTAssertEqual(effective, date(2026, 12, 21))
    }

    func test_effectiveExpiry_openedLimitAfterPrinted_printedWins() {
        let printed = date(2026, 12, 18)
        let effective = ExpiryStatusCalculator.effectiveExpiry(
            printed: printed, openedAt: date(2026, 12, 16), shelfLifeDays: 30, calendar: calendar
        )
        XCTAssertEqual(effective, printed)
    }

    func test_effectiveExpiry_sameDay_printedWins() {
        let printed = date(2026, 12, 21, hour: 9)
        let effective = ExpiryStatusCalculator.effectiveExpiry(
            printed: printed, openedAt: date(2026, 12, 16), shelfLifeDays: 5, calendar: calendar
        )
        XCTAssertEqual(effective, printed)
    }

    func test_effectiveExpiry_usesCalendarTimeZoneForOpenedDay() {
        // 23:30 UTC on Dec 16 is already Dec 17 in Tokyo, so the limit moves a day.
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let effective = ExpiryStatusCalculator.effectiveExpiry(
            printed: date(2027, 6, 1), openedAt: date(2026, 12, 16, hour: 23), shelfLifeDays: 2, calendar: tokyo
        )
        XCTAssertEqual(tokyo.dateComponents([.year, .month, .day], from: effective), DateComponents(year: 2026, month: 12, day: 19))
    }

    func test_item_isLimitedByOpening() {
        let opened = Item(name: "Milk", category: "Dairy", expiryDate: date(2027, 1, 20),
                          openedAt: date(2026, 12, 16), openedShelfLifeDays: 5)
        XCTAssertTrue(opened.isOpened)
        XCTAssertTrue(opened.isLimitedByOpening(calendar: calendar))
        XCTAssertEqual(opened.effectiveExpiryDate(calendar: calendar), date(2026, 12, 21))

        let sealed = Item(name: "Milk", category: "Dairy", expiryDate: date(2027, 1, 20))
        XCTAssertFalse(sealed.isOpened)
        XCTAssertFalse(sealed.isLimitedByOpening(calendar: calendar))
    }

    /// Guard: `Item.status` must judge an opened item by its effective date,
    /// not the printed one — otherwise colors, filters and stats disagree.
    func test_itemStatus_usesEffectiveExpiry() {
        let reference = date(2026, 12, 20)
        let opened = Item(name: "Milk", category: "Dairy", expiryDate: date(2027, 3, 1),
                          openedAt: date(2026, 12, 14), openedShelfLifeDays: 5)
        XCTAssertEqual(opened.status(referenceDate: reference, calendar: calendar, timeZone: utc), .expired)
        var sealed = opened
        sealed.openedAt = nil
        XCTAssertEqual(sealed.status(referenceDate: reference, calendar: calendar, timeZone: utc), .good)
    }
}
