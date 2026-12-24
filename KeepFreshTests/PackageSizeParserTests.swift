import XCTest
@testable import KeepFresh

final class PackageSizeParserTests: XCTestCase {

    private func size(_ lines: [String]) -> PackageSize? {
        PackageSizeParser.parse(lines: lines)
    }

    func test_grams() {
        XCTAssertEqual(size(["500 g"]), PackageSize(quantity: 500, unit: .gram))
        XCTAssertEqual(size(["500g e"]), PackageSize(quantity: 500, unit: .gram))
    }

    func test_kilograms() {
        XCTAssertEqual(size(["1kg"]), PackageSize(quantity: 1, unit: .kilogram))
    }

    func test_decimalPointAndComma() {
        XCTAssertEqual(size(["1.5 L"]), PackageSize(quantity: 1.5, unit: .liter))
        XCTAssertEqual(size(["1,5 L"]), PackageSize(quantity: 1.5, unit: .liter))
    }

    func test_thousandsComma() {
        XCTAssertEqual(size(["1,000 g"]), PackageSize(quantity: 1, unit: .kilogram))
    }

    func test_millilitres() {
        XCTAssertEqual(size(["750ml"]), PackageSize(quantity: 750, unit: .milliliter))
        XCTAssertEqual(size(["330 mL"]), PackageSize(quantity: 330, unit: .milliliter))
    }

    func test_centilitres_becomeMillilitres() {
        XCTAssertEqual(size(["75cl"]), PackageSize(quantity: 750, unit: .milliliter))
    }

    func test_largeAmounts_moveUpAUnit() {
        XCTAssertEqual(size(["1500 g"]), PackageSize(quantity: 1.5, unit: .kilogram))
        XCTAssertEqual(size(["2000ml"]), PackageSize(quantity: 2, unit: .liter))
    }

    func test_litreSpellings() {
        XCTAssertEqual(size(["2 litres"]), PackageSize(quantity: 2, unit: .liter))
        XCTAssertEqual(size(["1 Ltr"]), PackageSize(quantity: 1, unit: .liter))
    }

    func test_multipack_isPieces() {
        XCTAssertEqual(size(["6 x 330 ml"]), PackageSize(quantity: 6, unit: .piece))
        XCTAssertEqual(size(["4×125g"]), PackageSize(quantity: 4, unit: .piece))
    }

    func test_counts() {
        XCTAssertEqual(size(["12 eggs"]), PackageSize(quantity: 12, unit: .piece))
        XCTAssertEqual(size(["6 pcs"]), PackageSize(quantity: 6, unit: .piece))
        XCTAssertEqual(size(["30 tablets"]), PackageSize(quantity: 30, unit: .piece))
    }

    func test_packs() {
        XCTAssertEqual(size(["10 pack"]), PackageSize(quantity: 10, unit: .pack))
        XCTAssertEqual(size(["6-pack"]), PackageSize(quantity: 6, unit: .pack))
    }

    func test_nutritionLinesIgnored() {
        XCTAssertNil(size(["Per 100 g", "Fat 3.5 g", "Energy 250 kJ", "Sugars 4.8g", "Salt 0.1 g"]))
        XCTAssertNil(size(["Typical values per 100ml"]))
    }

    func test_netLineWins() {
        XCTAssertEqual(size(["Serves 4 · 125 g each", "Pasta 200g", "NET WT 400 g"]), PackageSize(quantity: 400, unit: .gram))
    }

    func test_firstLineWinsOtherwise() {
        XCTAssertEqual(size(["1 L", "Made with 250 ml cream"]), PackageSize(quantity: 1, unit: .liter))
    }

    func test_unitInsideWordDoesNotCount() {
        XCTAssertNil(size(["1 large loaf"]))
        XCTAssertNil(size(["Keep 2 glasses"]))
    }

    func test_tooLarge_ignored() {
        XCTAssertNil(size(["5000 kg"]))
    }

    func test_numberWithoutUnit_ignored() {
        XCTAssertNil(size(["Since 1923", "12345"]))
    }
}
