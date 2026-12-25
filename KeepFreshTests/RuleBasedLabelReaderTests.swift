import XCTest
@testable import KeepFresh

final class RuleBasedLabelReaderTests: XCTestCase {

    private let utc = TimeZone(identifier: "UTC")!
    private lazy var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }()

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private lazy var reader = RuleBasedLabelReader(
        catalog: ProductCatalog(entries: [
            .init(id: "milk", name: "Milk", category: "Dairy", synonyms: ["whole milk", "semi skimmed milk"], image: nil),
            .init(id: "yogurt", name: "Yogurt", category: "Dairy", synonyms: ["yoghurt"], image: nil),
            .init(id: "biscuits", name: "Biscuits", category: "Snacks", synonyms: ["cookies"], image: nil),
        ]),
        referenceDate: day(2026, 12, 24),
        calendar: calendar,
        locale: Locale(identifier: "en_GB")
    )

    func test_frontAndBack_fillsEverything() {
        let result = reader.read([
            RecognizedLine("Cravendale", height: 0.12),
            RecognizedLine("Semi Skimmed Milk", height: 0.08),
            RecognizedLine("1 L", height: 0.05),
            RecognizedLine("USE BY 02/01/2027", height: 0.02),
        ])
        XCTAssertEqual(result.name, "Milk")
        XCTAssertEqual(result.nameSource, .catalog)
        XCTAssertEqual(result.category, "Dairy")
        XCTAssertEqual(result.size, PackageSize(quantity: 1, unit: .liter))
        XCTAssertEqual(result.expiry?.date, day(2027, 1, 2))
    }

    func test_catalogMatchWithMarketingWords_isStillAWholeName() {
        let result = reader.read([
            RecognizedLine("Cravendale", height: 0.12),
            RecognizedLine("NEW Organic Whole Milk", height: 0.08),
        ])
        XCTAssertEqual(result.name, "Milk")
        XCTAssertEqual(result.nameSource, .catalog)
    }

    /// "Salsa de Soja" is soy sauce, not salsa: one word of a longer line.
    func test_catalogWordInsideLongerLine_isOnlyACatalogWord() {
        let result = reader.read([
            RecognizedLine("Fattoria", height: 0.12),
            RecognizedLine("Yogurt Mélange Fruits", height: 0.08),
        ])
        XCTAssertEqual(result.name, "Yogurt")
        XCTAssertEqual(result.nameSource, .catalogWord)
        XCTAssertEqual(result.category, "Dairy")
    }

    /// "COCOA" under "Lindt EXCELLENCE 90%": a flavour line, not the name.
    func test_catalogMatchBelowTheBiggestLines_isOnlyACatalogWord() {
        let result = reader.read([
            RecognizedLine("Lindt", height: 0.12),
            RecognizedLine("EXCELLENCE", height: 0.1),
            RecognizedLine("Dark Bar", height: 0.09),
            RecognizedLine("COOKIES", height: 0.06),
        ])
        XCTAssertEqual(result.name, "Biscuits")
        XCTAssertEqual(result.nameSource, .catalogWord)
    }

    func test_ingredientsDoNotNameTheProduct() {
        let result = reader.read([
            RecognizedLine("Ginger Snaps", height: 0.1),
            RecognizedLine("Ingredients: wheat flour, sugar, milk", height: 0.02),
            RecognizedLine("May contain milk", height: 0.02),
        ])
        XCTAssertEqual(result.name, "Ginger Snaps")
        XCTAssertNil(result.category)
    }

    func test_noCatalogMatch_usesBiggestSensibleLine_inTitleCase() {
        let result = reader.read([
            RecognizedLine("NEW", height: 0.2),
            RecognizedLine("500g", height: 0.15),
            RecognizedLine("SMOKED PAPRIKA HUMMUS", height: 0.1),
            RecognizedLine("Only the best since 1923", height: 0.03),
        ])
        XCTAssertEqual(result.name, "Smoked Paprika Hummus")
        XCTAssertEqual(result.nameSource, .guess)
        XCTAssertEqual(result.size, PackageSize(quantity: 500, unit: .gram))
    }

    func test_mixedCaseNameKept() {
        XCTAssertEqual(reader.read([RecognizedLine("Oat Barista Edition", height: 0.1)]).name, "Oat Barista Edition")
    }

    func test_categoryWordOnPack() {
        let result = reader.read([
            RecognizedLine("Garden Peas", height: 0.1),
            RecognizedLine("FROZEN", height: 0.05),
        ])
        XCTAssertEqual(result.name, "Garden Peas")
        XCTAssertEqual(result.category, "Frozen")
    }

    func test_backOfPackOnly_givesDateWithoutName() {
        let result = reader.read([
            RecognizedLine("BEST BEFORE", height: 0.03),
            RecognizedLine("14/05/2027", height: 0.03),
            RecognizedLine("L2345 12:04", height: 0.02),
        ])
        XCTAssertEqual(result.expiry?.date, day(2027, 5, 14))
        XCTAssertNil(result.name)
        XCTAssertNil(result.nameSource)
    }

    func test_catalogOnlyCheckedOnBiggestLines() {
        var lines = (1...RuleBasedLabelReader.catalogLineLimit).map { RecognizedLine("Line \($0) text", height: 0.2) }
        lines.append(RecognizedLine("cookies", height: 0.01))
        XCTAssertNotEqual(reader.read(lines).name, "Biscuits")
    }

    func test_nothingRecognised_isEmpty() {
        XCTAssertTrue(reader.read([]).isEmpty)
        XCTAssertTrue(reader.read([RecognizedLine("  ")]).isEmpty)
    }

    func test_readingOrderUsedForDates() {
        // Same height, so the order given (top to bottom) decides.
        let result = reader.read([
            RecognizedLine("EXP 10/02/2027"),
            RecognizedLine("EXP 20/02/2027"),
        ])
        XCTAssertEqual(result.expiry?.date, day(2027, 2, 10))
    }
}
