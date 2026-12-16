import XCTest
@testable import KeepFresh

final class OpenedItemTextTests: XCTestCase {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private let locale = Locale(identifier: "en_US")

    private func day(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: month == 1 ? 2027 : 2026, month: month, day: day, hour: hour))!
    }

    private func item(printed: Date, openedAt: Date? = nil, days: Int? = nil) -> Item {
        Item(name: "Milk", category: "Dairy", expiryDate: printed, openedAt: openedAt, openedShelfLifeDays: days)
    }

    func test_sealedItem_hasNoOpenedText() {
        let sealed = item(printed: day(1, 20))
        XCTAssertNil(OpenedItemText.badge(for: sealed, referenceDate: day(12, 17), calendar: calendar))
        XCTAssertEqual(OpenedItemText.rowPrefix(for: sealed), "")
        XCTAssertNil(OpenedItemText.useBy(for: sealed, calendar: calendar, locale: locale))
    }

    func test_badge_countsDaysLeftToTheOpenedDate() {
        let opened = item(printed: day(1, 20), openedAt: day(12, 16, hour: 18), days: 5) // use by Dec 21
        let now = day(12, 18, hour: 9)
        XCTAssertEqual(OpenedItemText.badge(for: opened, referenceDate: now, calendar: calendar), "Opened · 3 days left")
        XCTAssertEqual(OpenedItemText.badge(for: opened, referenceDate: day(12, 20), calendar: calendar), "Opened · 1 day left")
        XCTAssertEqual(OpenedItemText.badge(for: opened, referenceDate: day(12, 21, hour: 20), calendar: calendar), "Opened · Last day")
        XCTAssertEqual(OpenedItemText.badge(for: opened, referenceDate: day(12, 22), calendar: calendar), "Opened · Expired")
        XCTAssertEqual(OpenedItemText.rowPrefix(for: opened), "Opened · ")
    }

    func test_useBy_namesTheOpenedDate() {
        let opened = item(printed: day(1, 20), openedAt: day(12, 16), days: 5)
        let useBy = OpenedItemText.useBy(for: opened, calendar: calendar, locale: locale)
        XCTAssertEqual(useBy?.date, day(12, 21))
        XCTAssertEqual(useBy?.source, "(opened Dec 16)")
    }

    func test_useBy_printedDateFirst_saysPrinted() {
        let opened = item(printed: day(12, 18), openedAt: day(12, 16), days: 30)
        let useBy = OpenedItemText.useBy(for: opened, calendar: calendar, locale: locale)
        XCTAssertEqual(useBy?.date, day(12, 18))
        XCTAssertEqual(useBy?.source, "(printed)")
    }
}
