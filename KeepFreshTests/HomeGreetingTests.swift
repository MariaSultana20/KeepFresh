import XCTest
@testable import KeepFresh

final class HomeGreetingTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func greeting(atHour hour: Int, minute: Int = 0) -> String {
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: hour, minute: minute))!
        return HomeGreeting.text(for: date, calendar: calendar)
    }

    func test_morning_startsAtFive() {
        XCTAssertEqual(greeting(atHour: 4, minute: 59), "Good evening")
        XCTAssertEqual(greeting(atHour: 5), "Good morning")
        XCTAssertEqual(greeting(atHour: 11, minute: 59), "Good morning")
    }

    func test_afternoon_runsFromNoonToFive() {
        XCTAssertEqual(greeting(atHour: 12), "Good afternoon")
        XCTAssertEqual(greeting(atHour: 16, minute: 59), "Good afternoon")
    }

    func test_evening_coversLateNight() {
        XCTAssertEqual(greeting(atHour: 17), "Good evening")
        XCTAssertEqual(greeting(atHour: 23, minute: 59), "Good evening")
        XCTAssertEqual(greeting(atHour: 0), "Good evening")
    }

    func test_usesTheCalendarsTimeZone() {
        // 09:00 UTC is 18:00 in Tokyo.
        var tokyo = calendar
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 9))!
        XCTAssertEqual(HomeGreeting.text(for: date, calendar: calendar), "Good morning")
        XCTAssertEqual(HomeGreeting.text(for: date, calendar: tokyo), "Good evening")
    }
}
