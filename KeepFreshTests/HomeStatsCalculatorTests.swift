import XCTest
@testable import KeepFresh

final class HomeStatsCalculatorTests: XCTestCase {

    private func calendar(_ timeZone: String = "UTC", firstWeekday: Int = 1) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZone)!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(
        _ year: Int, _ month: Int, _ day: Int, hour: Int = 12, in calendar: Calendar? = nil
    ) -> Date {
        (calendar ?? self.calendar()).date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func item(_ name: String, expires: Date, category: String = "Dairy") -> Item {
        Item(name: name, category: category, expiryDate: expires)
    }

    private func event(
        _ name: String = "Milk", kind: ItemEvent.Kind = .used, on date: Date,
        status: ExpiryStatus = .good, daysFromExpiry: Int = 5, category: String = "Dairy"
    ) -> ItemEvent {
        ItemEvent(
            itemID: UUID(), itemName: name, category: category, quantity: 1, unit: .piece,
            kind: kind, date: date, statusAtEvent: status, daysFromExpiry: daysFromExpiry
        )
    }

    private func calculator(now: Date, calendar: Calendar? = nil, soonDays: Int = 7) -> HomeStatsCalculator {
        HomeStatsCalculator(now: now, calendar: calendar ?? self.calendar(), policy: ExpiryPolicy(expiringSoonDays: soonDays))
    }

    // MARK: Empty input

    func test_emptyInput() {
        let stats = calculator(now: date(2026, 12, 16))
        XCTAssertEqual(stats.stockHealth([]), StockHealth())
        XCTAssertEqual(stats.overdue([]), [])
        XCTAssertEqual(stats.weekDays([]).count, 7)
        XCTAssertTrue(stats.weekDays([]).allSatisfy { $0.items.isEmpty && $0.mostUrgentStatus == nil })
        XCTAssertTrue(stats.dayMarks([]).isEmpty)
        let progress = stats.progress([], period: .month)
        XCTAssertEqual(progress.total, 0)
        XCTAssertNil(progress.savedPercent)
        XCTAssertEqual(stats.monthlyTrend([], endingWith: date(2026, 12, 16)), [])
        XCTAssertEqual(stats.discardTiming([], inMonthOf: date(2026, 12, 1)).map(\.count), [0, 0, 0, 0])
        XCTAssertEqual(stats.wasteByCategory([], inMonthOf: date(2026, 12, 1)), [])
        XCTAssertEqual(stats.mostWasted([]), [])
        XCTAssertEqual(stats.activity([], inMonthOf: date(2026, 12, 1)).count, 31)
    }

    // MARK: Items

    func test_stockHealth_followsPolicy() {
        let items = [
            item("Old", expires: date(2026, 12, 15)),
            item("Today", expires: date(2026, 12, 16)),
            item("Edge", expires: date(2026, 12, 23)),
            item("Later", expires: date(2026, 12, 24)),
        ]
        XCTAssertEqual(
            calculator(now: date(2026, 12, 16)).stockHealth(items),
            StockHealth(expired: 1, expiringSoon: 2, good: 1)
        )
        XCTAssertEqual(
            calculator(now: date(2026, 12, 16), soonDays: 3).stockHealth(items),
            StockHealth(expired: 1, expiringSoon: 1, good: 2)
        )
    }

    func test_overdue_oldestFirst() {
        let items = [
            item("B", expires: date(2026, 12, 14)),
            item("A", expires: date(2026, 12, 10)),
            item("C", expires: date(2026, 12, 16)),
        ]
        XCTAssertEqual(calculator(now: date(2026, 12, 16)).overdue(items).map(\.name), ["A", "B"])
    }

    func test_weekDays_startTodayAndGroupItems() {
        let items = [
            item("Yogurt", expires: date(2026, 12, 16, hour: 23)),
            item("Butter", expires: date(2026, 12, 16, hour: 1)),
            item("Cheese", expires: date(2026, 12, 22)),
            item("Outside", expires: date(2026, 12, 23)),
            item("Past", expires: date(2026, 12, 15)),
        ]
        let days = calculator(now: date(2026, 12, 16, hour: 9)).weekDays(items)
        XCTAssertEqual(days.first?.date, date(2026, 12, 16, hour: 0))
        XCTAssertEqual(days.last?.date, date(2026, 12, 22, hour: 0))
        XCTAssertEqual(days[0].items.map(\.name), ["Butter", "Yogurt"])
        XCTAssertEqual(days[0].mostUrgentStatus, .expiringSoon)
        XCTAssertEqual(days[6].items.map(\.name), ["Cheese"])
        XCTAssertEqual(days.flatMap(\.items).count, 3)
    }

    func test_weekDays_acrossMonthAndYearEnd() {
        let days = calculator(now: date(2026, 12, 29)).weekDays([item("Jam", expires: date(2027, 1, 2))])
        XCTAssertEqual(days.map { calendar().component(.day, from: $0.date) }, [29, 30, 31, 1, 2, 3, 4])
        XCTAssertEqual(days[4].items.map(\.name), ["Jam"])
    }

    func test_weekDays_acrossDSTChange_stayOnMidnight() {
        // Europe/Berlin leaves summer time on Sunday 25 October 2026 (a 25-hour day).
        let berlin = calendar("Europe/Berlin")
        let now = date(2026, 10, 23, in: berlin)
        let days = calculator(now: now, calendar: berlin).weekDays([
            item("Eggs", expires: date(2026, 10, 26, hour: 8, in: berlin)),
        ])
        XCTAssertEqual(days.count, 7)
        for day in days {
            XCTAssertEqual(berlin.dateComponents([.hour, .minute], from: day.date), DateComponents(hour: 0, minute: 0))
        }
        XCTAssertEqual(days.map { berlin.component(.day, from: $0.date) }, [23, 24, 25, 26, 27, 28, 29])
        XCTAssertEqual(days[3].items.map(\.name), ["Eggs"])
    }

    func test_otherTimeZone_groupsByLocalDay() {
        // 23:30 in Tokyo on Dec 16 is 14:30 UTC on Dec 16; 08:00 Tokyo Dec 17 is 23:00 UTC Dec 16.
        let tokyo = calendar("Asia/Tokyo")
        let now = date(2026, 12, 16, hour: 10, in: tokyo)
        let late = date(2026, 12, 17, hour: 8, in: tokyo)
        let marks = calculator(now: now, calendar: tokyo).dayMarks([item("Tofu", expires: late)])
        XCTAssertEqual(marks.keys.map { tokyo.component(.day, from: $0) }, [17])
        // The same instant is still Dec 16 in UTC.
        let utcMarks = calculator(now: now).dayMarks([item("Tofu", expires: late)])
        XCTAssertEqual(utcMarks.keys.map { calendar().component(.day, from: $0) }, [16])
    }

    func test_dayMarks_countAndMostUrgent() {
        let items = [
            item("A", expires: date(2026, 12, 15, hour: 3)),
            item("B", expires: date(2026, 12, 20)),
            item("C", expires: date(2026, 12, 20, hour: 20)),
            item("D", expires: date(2027, 1, 30)),
        ]
        let marks = calculator(now: date(2026, 12, 16)).dayMarks(items)
        XCTAssertEqual(marks[date(2026, 12, 15, hour: 0)], DayMark(count: 1, mostUrgentStatus: .expired))
        XCTAssertEqual(marks[date(2026, 12, 20, hour: 0)], DayMark(count: 2, mostUrgentStatus: .expiringSoon))
        XCTAssertEqual(marks[date(2027, 1, 30, hour: 0)], DayMark(count: 1, mostUrgentStatus: .good))
    }

    func test_itemsExpiringOn() {
        let items = [item("Z", expires: date(2026, 12, 20, hour: 22)), item("A", expires: date(2026, 12, 20, hour: 1)), item("X", expires: date(2026, 12, 21))]
        XCTAssertEqual(calculator(now: date(2026, 12, 16)).items(items, expiringOn: date(2026, 12, 20, hour: 15)).map(\.name), ["A", "Z"])
    }

    // MARK: Progress

    func test_progress_savedPercentAndJustInTime() {
        let now = date(2026, 12, 16)
        let events = [
            event(on: date(2026, 12, 2), status: .expiringSoon),
            event(on: date(2026, 12, 3), status: .good),
            event(on: date(2026, 12, 4), status: .expired, daysFromExpiry: -1),
            event(kind: .discarded, on: date(2026, 12, 5)),
            event(on: date(2026, 11, 30), status: .expiringSoon), // previous month
        ]
        let progress = calculator(now: now).progress(events, period: .month)
        XCTAssertEqual(progress.used, 3)
        XCTAssertEqual(progress.discarded, 1)
        XCTAssertEqual(progress.usedJustInTime, 1)
        XCTAssertEqual(progress.savedPercent, 75)
    }

    func test_savedPercent_roundsAndIsNilWithoutEvents() {
        XCTAssertNil(HomeStatsCalculator.savedPercent(used: 0, discarded: 0))
        XCTAssertEqual(HomeStatsCalculator.savedPercent(used: 2, discarded: 1), 67)
        XCTAssertEqual(HomeStatsCalculator.savedPercent(used: 0, discarded: 3), 0)
        XCTAssertEqual(HomeStatsCalculator.savedPercent(used: 4, discarded: 0), 100)
    }

    func test_savedPercent_neverRoundsToAnAllOrNothingItIsNot() {
        XCTAssertEqual(HomeStatsCalculator.savedPercent(used: 199, discarded: 1), 99)
        XCTAssertEqual(HomeStatsCalculator.savedPercent(used: 1, discarded: 300), 1)
        XCTAssertEqual(HomeStatsCalculator.savedPercent(used: 1, discarded: 0), 100)
        XCTAssertEqual(HomeStatsCalculator.savedPercent(used: 0, discarded: 1), 0)
    }

    func test_progress_eachPeriodIsToDate() {
        // Wednesday 16 December 2026, Sunday-first weeks.
        let now = date(2026, 12, 16, hour: 15)
        let events = [
            event(on: date(2026, 12, 13, hour: 0)),   // Sunday, first moment of the week
            event(on: date(2026, 12, 12, hour: 23)),  // Saturday, last week
            event(on: date(2026, 12, 1, hour: 0)),    // first moment of the month
            event(on: date(2026, 1, 1, hour: 0)),     // first moment of the year
            event(on: date(2025, 12, 31, hour: 23)),  // last year
            event(on: date(2026, 12, 16, hour: 18)),  // later today: not yet happened
        ]
        let stats = calculator(now: now)
        XCTAssertEqual(stats.progress(events, period: .week).used, 1)
        XCTAssertEqual(stats.progress(events, period: .month).used, 3)
        XCTAssertEqual(stats.progress(events, period: .year).used, 4)
        XCTAssertEqual(stats.interval(for: .week).start, date(2026, 12, 13, hour: 0))
        XCTAssertEqual(stats.interval(for: .week).end, now)
    }

    func test_progress_week_followsFirstWeekday() {
        let now = date(2026, 12, 16)
        let sundayEvent = [event(on: date(2026, 12, 13))]
        XCTAssertEqual(calculator(now: now, calendar: calendar(firstWeekday: 1)).progress(sundayEvent, period: .week).used, 1)
        XCTAssertEqual(calculator(now: now, calendar: calendar(firstWeekday: 2)).progress(sundayEvent, period: .week).used, 0)
        XCTAssertEqual(calculator(now: now, calendar: calendar(firstWeekday: 2)).interval(for: .week).start, date(2026, 12, 14, hour: 0))
    }

    func test_progress_onFirstDayOfPeriod() {
        // Friday 1 January 2027, just after midnight: every period has just begun.
        let now = date(2027, 1, 1, hour: 0)
        let stats = calculator(now: now, calendar: calendar(firstWeekday: 6))
        for period in ProgressPeriod.allCases {
            let progress = stats.progress([event(on: date(2026, 12, 31, hour: 23))], period: period)
            XCTAssertEqual(progress.interval.start, now, "\(period)")
            XCTAssertEqual(progress.total, 0, "\(period)")
        }
    }

    func test_progressInMonth_coversWholeMonth() {
        let stats = calculator(now: date(2026, 12, 16))
        let events = [event(on: date(2026, 11, 30, hour: 23)), event(on: date(2026, 11, 1, hour: 0)), event(on: date(2026, 12, 1, hour: 0))]
        XCTAssertEqual(stats.progress(events, inMonthOf: date(2026, 11, 15)).used, 2)
    }

    // MARK: Insights

    func test_activity_oneEntryPerDay() {
        let stats = calculator(now: date(2026, 12, 16))
        let days = stats.activity([
            event(on: date(2027, 2, 3)), event(kind: .discarded, on: date(2027, 2, 3, hour: 20)), event(on: date(2027, 3, 1)),
        ], inMonthOf: date(2027, 2, 10))
        XCTAssertEqual(days.count, 28)
        XCTAssertEqual(days[2], DayActivity(date: date(2027, 2, 3, hour: 0), used: 1, discarded: 1))
        XCTAssertEqual(days.reduce(0) { $0 + $1.used + $1.discarded }, 2)
    }

    func test_monthlyTrend_skipsMonthsBeforeFirstEvent() {
        let stats = calculator(now: date(2026, 12, 16))
        let events = [
            event(on: date(2026, 10, 5)), event(kind: .discarded, on: date(2026, 10, 9)),
            event(on: date(2026, 12, 2)),
        ]
        let trend = stats.monthlyTrend(events, endingWith: date(2026, 12, 16))
        XCTAssertEqual(trend.map(\.month), [date(2026, 10, 1, hour: 0), date(2026, 11, 1, hour: 0), date(2026, 12, 1, hour: 0)])
        XCTAssertEqual(trend.map(\.savedPercent), [50, nil, 100])
    }

    func test_monthlyTrend_capsAtSixMonthsAcrossYear() {
        let stats = calculator(now: date(2027, 2, 16))
        let trend = stats.monthlyTrend([event(on: date(2026, 1, 5))], endingWith: date(2027, 2, 16))
        XCTAssertEqual(trend.count, 6)
        XCTAssertEqual(trend.first?.month, date(2026, 9, 1, hour: 0))
        XCTAssertEqual(trend.last?.month, date(2027, 2, 1, hour: 0))
    }

    func test_discardTiming_bucketEdges() {
        XCTAssertEqual(DiscardTiming(daysFromExpiry: 1), .beforeExpiry)
        XCTAssertEqual(DiscardTiming(daysFromExpiry: 0), .onTheDay)
        XCTAssertEqual(DiscardTiming(daysFromExpiry: -1), .oneToThreeDaysLate)
        XCTAssertEqual(DiscardTiming(daysFromExpiry: -3), .oneToThreeDaysLate)
        XCTAssertEqual(DiscardTiming(daysFromExpiry: -4), .fourPlusDaysLate)

        let month = date(2026, 12, 1)
        let events = [0, 1, -1, -3, -4, -10].map { event(kind: .discarded, on: date(2026, 12, 5), daysFromExpiry: $0) }
            + [event(kind: .used, on: date(2026, 12, 5), daysFromExpiry: -10)]
        XCTAssertEqual(
            calculator(now: date(2026, 12, 16)).discardTiming(events, inMonthOf: month).map(\.count),
            [1, 1, 2, 2]
        )
    }

    func test_wasteByCategory_groupsPastTopFiveIntoOther() {
        let counts = ["Dairy": 4, "Bakery": 3, "Meat": 3, "Fruit": 2, "Snacks": 2, "Drinks": 1, "Frozen": 1]
        let events = counts.flatMap { category, count in
            (0..<count).map { _ in event(kind: .discarded, on: date(2026, 12, 5), category: category) }
        } + [event(kind: .used, on: date(2026, 12, 5), category: "Drinks")]
        let result = calculator(now: date(2026, 12, 16)).wasteByCategory(events, inMonthOf: date(2026, 12, 1))
        XCTAssertEqual(result.map(\.category), ["Dairy", "Bakery", "Meat", "Fruit", "Snacks", "Other"])
        XCTAssertEqual(result.map(\.count), [4, 3, 3, 2, 2, 2])
        XCTAssertEqual(result.last?.isOther, true)
    }

    func test_wasteByCategory_noOtherAtFiveOrFewer() {
        let events = ["A", "B", "C", "D", "E"].map { event(kind: .discarded, on: date(2026, 12, 5), category: $0) }
        let result = calculator(now: date(2026, 12, 16)).wasteByCategory(events, inMonthOf: date(2026, 12, 1))
        XCTAssertEqual(result.count, 5)
        XCTAssertFalse(result.contains { $0.isOther })
    }

    func test_mostWasted() {
        let now = date(2026, 12, 16)
        let events = [
            event("Bread", kind: .discarded, on: date(2026, 12, 1)),
            event("bread ", kind: .discarded, on: date(2026, 12, 10)),
            event(" Bread", kind: .discarded, on: date(2026, 11, 1)),
            event("Milk", kind: .discarded, on: date(2026, 12, 2)),
            event("Milk", kind: .discarded, on: date(2026, 12, 3)),
            event("Lettuce", kind: .discarded, on: date(2026, 12, 4)), // only once
            event("Cream", kind: .discarded, on: date(2026, 12, 4)),
            event("Cream", kind: .used, on: date(2026, 12, 5)),         // used doesn't count
            event("Ham", kind: .discarded, on: date(2026, 9, 1)),       // older than 90 days
            event("Ham", kind: .discarded, on: date(2026, 9, 2)),
            event("Apples", kind: .discarded, on: date(2026, 12, 1)),
            event("Apples", kind: .discarded, on: date(2026, 12, 2)),
            event("Zucchini", kind: .discarded, on: date(2026, 12, 1)),
            event("Zucchini", kind: .discarded, on: date(2026, 12, 2)),
        ]
        let result = calculator(now: now).mostWasted(events)
        XCTAssertEqual(result.map(\.name), ["bread", "Apples", "Milk"])
        XCTAssertEqual(result.map(\.count), [3, 2, 2])
    }

    // MARK: Opened items

    func test_openedItem_countsByEffectiveDate() {
        let now = date(2026, 12, 16)
        var milk = item("Milk", expires: date(2027, 2, 1))
        milk.openedAt = date(2026, 12, 10)
        milk.openedShelfLifeDays = 3 // use by Dec 13 → expired
        let stats = calculator(now: now)

        XCTAssertEqual(stats.stockHealth([milk]).expired, 1)
        XCTAssertEqual(stats.items([milk], expiringOn: date(2026, 12, 13)).map(\.id), [milk.id])
    }
}
