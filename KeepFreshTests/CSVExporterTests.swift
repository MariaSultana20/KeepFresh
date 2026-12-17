import XCTest
@testable import KeepFresh

final class CSVExporterTests: XCTestCase {

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private var exporter: CSVExporter {
        CSVExporter(referenceDate: date(2026, 12, 17), policy: .default, calendar: calendar)
    }

    func test_field_quotesOnlyWhenNeeded() {
        XCTAssertEqual(CSVExporter.field("Milk"), "Milk")
        XCTAssertEqual(CSVExporter.field("Eggs, free range"), "\"Eggs, free range\"")
        XCTAssertEqual(CSVExporter.field("12\" pizza"), "\"12\"\" pizza\"")
        XCTAssertEqual(CSVExporter.field("line one\nline two"), "\"line one\nline two\"")
    }

    func test_number_isLocaleFree() {
        XCTAssertEqual(CSVExporter.number(2), "2")
        XCTAssertEqual(CSVExporter.number(1.5), "1.5")
        XCTAssertEqual(CSVExporter.number(1000), "1000")
    }

    func test_fileData_startsWithBOM() {
        let data = CSVExporter.fileData("a,b\r\n")
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertEqual(String(decoding: data.dropFirst(3), as: UTF8.self), "a,b\r\n")
    }

    func test_itemsCSV_writesHeaderAndOneRowPerItem() {
        let yogurt = Item(
            name: "Crème fraîche, light", category: "Dairy", quantity: 1.5, unit: .liter,
            purchaseDate: date(2026, 12, 10), expiryDate: date(2026, 12, 30), note: "Top \"shelf\"",
            openedAt: date(2026, 12, 15), openedShelfLifeDays: 4, createdAt: date(2026, 12, 10)
        )
        let rice = Item(name: "Rice", category: "Pantry", expiryDate: date(2027, 6, 1), createdAt: date(2026, 11, 1))

        let lines = exporter.itemsCSV([rice, yogurt]).components(separatedBy: "\r\n")

        XCTAssertEqual(lines[0], CSVExporter.itemsHeader.joined(separator: ","))
        // Opened on the 15th with 4 days: effective expiry is the 19th → expiring soon, listed first.
        XCTAssertEqual(
            lines[1],
            "\"Crème fraîche, light\",Dairy,1.5,L,2026-12-10,2026-12-30,2026-12-19,expiringSoon,2026-12-15,\"Top \"\"shelf\"\"\",2026-12-10"
        )
        XCTAssertEqual(lines[2], "Rice,Pantry,1,pcs,,2027-06-01,2027-06-01,good,,,2026-11-01")
        XCTAssertEqual(lines.count, 4, "ends with a line break")
    }

    func test_historyCSV_newestFirst_withOutcomeWords() {
        let used = ItemEvent(
            itemID: UUID(), itemName: "Milk", category: "Dairy", quantity: 1, unit: .liter,
            kind: .used, date: date(2026, 12, 1), statusAtEvent: .good, daysFromExpiry: 3
        )
        let thrown = ItemEvent(
            itemID: UUID(), itemName: "Bread", category: "Bakery", quantity: 2, unit: .piece,
            kind: .discarded, date: date(2026, 12, 5), statusAtEvent: .expired, daysFromExpiry: -2
        )

        let lines = exporter.historyCSV([used, thrown]).components(separatedBy: "\r\n")

        XCTAssertEqual(lines[0], "date,item,category,quantity,unit,outcome,days_from_expiry")
        XCTAssertEqual(lines[1], "2026-12-05,Bread,Bakery,2,pcs,thrown_away,-2")
        XCTAssertEqual(lines[2], "2026-12-01,Milk,Dairy,1,L,used,3")
    }
}
