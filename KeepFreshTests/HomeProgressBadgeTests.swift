import XCTest
@testable import KeepFresh

final class HomeProgressBadgeTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func event(_ kind: ItemEvent.Kind, on date: Date) -> ItemEvent {
        ItemEvent(
            itemID: UUID(), itemName: "Milk", category: "Dairy", quantity: 1, unit: .piece,
            kind: kind, date: date, statusAtEvent: .good, daysFromExpiry: 3
        )
    }

    private func events(used: Int, discarded: Int, on date: Date) -> [ItemEvent] {
        (0..<used).map { _ in event(.used, on: date) } + (0..<discarded).map { _ in event(.discarded, on: date) }
    }

    private func badge(_ events: [ItemEvent], now: Date) -> HomeProgressBadge? {
        HomeProgressBadge(events: events, stats: HomeStatsCalculator(now: now, calendar: calendar))
    }

    // MARK: Visibility

    func test_noEvents_noBadge() {
        XCTAssertNil(badge([], now: date(2026, 12, 16)))
    }

    func test_onlyPastMonthEvents_noBadge() {
        let past = events(used: 3, discarded: 1, on: date(2026, 11, 20))
        XCTAssertNil(badge(past, now: date(2026, 12, 16)))
    }

    func test_monthBoundary_lastMinuteOfPreviousMonthIsLeftOut() {
        let events = [
            event(.discarded, on: date(2026, 11, 30, hour: 23, minute: 59)),
            event(.used, on: date(2026, 12, 1, hour: 0, minute: 0)),
        ]
        XCTAssertEqual(badge(events, now: date(2026, 12, 1, hour: 8))?.percent, 100)
    }

    func test_firstOfTheMonth_lastMonthsActivityHidesTheBadge() {
        let events = events(used: 2, discarded: 0, on: date(2026, 11, 30, hour: 18))
        XCTAssertNil(badge(events, now: date(2026, 12, 1, hour: 0, minute: 5)))
    }

    // MARK: Percent and tier

    func test_allThrownAway_isARedZero() {
        let badge = badge(events(used: 0, discarded: 1, on: date(2026, 12, 2)), now: date(2026, 12, 16))
        XCTAssertEqual(badge?.percent, 0)
        XCTAssertEqual(badge?.tier, .low)
    }

    func test_allUsed_isAGreenHundred() {
        let badge = badge(events(used: 1, discarded: 0, on: date(2026, 12, 2)), now: date(2026, 12, 16))
        XCTAssertEqual(badge?.percent, 100)
        XCTAssertEqual(badge?.tier, .good)
    }

    func test_halfAndHalf_isAmber() {
        let badge = badge(events(used: 1, discarded: 1, on: date(2026, 12, 2)), now: date(2026, 12, 16))
        XCTAssertEqual(badge?.percent, 50)
        XCTAssertEqual(badge?.tier, .fair)
    }

    func test_threeOfFour_isGreenAtTheBoundary() {
        let badge = badge(events(used: 3, discarded: 1, on: date(2026, 12, 2)), now: date(2026, 12, 16))
        XCTAssertEqual(badge?.percent, 75)
        XCTAssertEqual(badge?.tier, .good)
    }

    func test_tierFollowsTheShownNumber() {
        // 47 of 63 is 74.6 %, shown as 75 %: green, not amber.
        let badge = badge(events(used: 47, discarded: 16, on: date(2026, 12, 2)), now: date(2026, 12, 16))
        XCTAssertEqual(badge?.percent, 75)
        XCTAssertEqual(badge?.tier, .good)
    }

    func test_tierEdges() {
        XCTAssertEqual(HomeProgressBadge.Tier(percent: 74), .fair)
        XCTAssertEqual(HomeProgressBadge.Tier(percent: 50), .fair)
        XCTAssertEqual(HomeProgressBadge.Tier(percent: 49), .low)
        XCTAssertEqual(HomeProgressBadge.Tier(percent: 1), .low)
    }

    func test_nearlyAll_neverRoundsToAllOrNothing() {
        XCTAssertEqual(badge(events(used: 199, discarded: 1, on: date(2026, 12, 2)), now: date(2026, 12, 16))?.percent, 99)
        XCTAssertEqual(badge(events(used: 1, discarded: 300, on: date(2026, 12, 2)), now: date(2026, 12, 16))?.percent, 1)
    }

    // MARK: Text

    func test_text_followsLocale() {
        let badge = HomeProgressBadge(percent: 80)
        XCTAssertEqual(badge.text(locale: Locale(identifier: "en_US")), "80%")
        let french = badge.text(locale: Locale(identifier: "fr_FR"))
        XCTAssertTrue(french.hasPrefix("80"), french)
        XCTAssertTrue(french.hasSuffix("%"), french)
        XCTAssertNotEqual(french, "80%", "French puts a space before the sign")
    }

    func test_accessibilityValue() {
        XCTAssertEqual(
            HomeProgressBadge(percent: 80).accessibilityValue(locale: Locale(identifier: "en_US")),
            "80% used this month"
        )
    }
}
