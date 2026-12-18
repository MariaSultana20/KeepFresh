import XCTest
@testable import KeepFresh

final class ItemRowTextTests: XCTestCase {

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private var today: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 10))! }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: today)!
    }

    private func subtitle(_ item: Item) -> String {
        ItemRowText.subtitle(for: item, referenceDate: today, calendar: calendar)
    }

    func test_sealedItem_putsExpiryFirstAndLeavesOutCategory() {
        let item = Item(name: "Milk", category: "Dairy", quantity: 2, unit: .piece, expiryDate: day(2))
        XCTAssertEqual(subtitle(item), "Expires in 2 days · 2 pcs")
    }

    func test_openedItem_keepsExpiryFirst() {
        // Opened today with a 3-day shelf life, printed date far away:
        // the row shows the opened deadline.
        let item = Item(
            name: "Yogurt", category: "Dairy", quantity: 500, unit: .gram,
            expiryDate: day(30), openedAt: today, openedShelfLifeDays: 3
        )
        XCTAssertEqual(subtitle(item), "Expires in 3 days · Opened · 500 g")
    }

    func test_expiredItem() {
        let item = Item(name: "Bread", category: "Bakery", expiryDate: day(-1))
        XCTAssertEqual(subtitle(item), "Expired yesterday · 1 pc")
    }

    func test_onePiece_isSingular_otherUnitsUnchanged() {
        XCTAssertEqual(ItemRowText.quantity(1, unit: .piece), "1 pc")
        XCTAssertEqual(ItemRowText.quantity(2, unit: .piece), "2 pcs")
        XCTAssertEqual(ItemRowText.quantity(1.5, unit: .piece), "1.5 pcs")
        XCTAssertEqual(ItemRowText.quantity(1, unit: .liter), "1 L")
        XCTAssertEqual(ItemRowText.quantity(1, unit: .pack), "1 pack")
    }

    func test_groupSummary_putsNextDateFirst_andUsesSingularPiece() {
        let first = Item(name: "Eggs", category: "Dairy", quantity: 0.5, unit: .piece, expiryDate: day(2))
        let second = Item(name: "Eggs", category: "Dairy", quantity: 0.5, unit: .piece, expiryDate: day(5))
        let group = ItemsGroup(nameKey: "eggs", batches: [first, second])
        let summary = group.summary(calendar: calendar, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(summary, "Next Dec 20 · 2 batches · 1 pc")
    }
}
