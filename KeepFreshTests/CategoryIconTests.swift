import XCTest
@testable import KeepFresh

final class CategoryIconTests: XCTestCase {

    func testEveryPresetCategoryHasABundledIcon() {
        for category in CategoryIcon.presetCategories {
            XCTAssertNotNil(
                UIImage(named: CategoryIcon.assetName(for: category)),
                "Missing icon asset for preset category \(category)"
            )
        }
    }

    func testGenericFallbackIconIsBundled() {
        XCTAssertNotNil(UIImage(named: "Categories/Other"))
    }

    func testPresetMatchingResolvesNamesAndAliases() {
        XCTAssertEqual(CategoryIcon.presetMatching("dairy"), "Dairy")
        XCTAssertEqual(CategoryIcon.presetMatching(" Meat "), "Meat & Seafood")
        XCTAssertEqual(CategoryIcon.presetMatching("drinks"), "Beverages")
        XCTAssertEqual(CategoryIcon.presetMatching("Toiletries"), "Personal Care")
    }

    func testPresetMatchingIsNilForUnknownText() {
        XCTAssertNil(CategoryIcon.presetMatching("Spices"))
        XCTAssertNil(CategoryIcon.presetMatching(""))
        XCTAssertNil(CategoryIcon.presetMatching("Other"))
    }

    func testMatchingIgnoresCaseAndWhitespace() {
        XCTAssertEqual(CategoryIcon.assetName(for: "  frozen \n"), "Categories/Frozen")
        XCTAssertEqual(CategoryIcon.assetName(for: "MEAT & SEAFOOD"), "Categories/MeatSeafood")
    }

    func testCommonAliasesMapToTheirCategory() {
        XCTAssertEqual(CategoryIcon.assetName(for: "Toiletries"), "Categories/PersonalCare")
        XCTAssertEqual(CategoryIcon.assetName(for: "Pets"), "Categories/Pet")
        XCTAssertEqual(CategoryIcon.assetName(for: "Makeup"), "Categories/Cosmetics")
    }

    func testUnknownCategoryFallsBackToGenericPackage() {
        XCTAssertEqual(CategoryIcon.assetName(for: "Garden"), "Categories/Other")
        XCTAssertEqual(CategoryIcon.assetName(for: ""), "Categories/Other")
        XCTAssertNotNil(CategoryIcon.image(for: "Garden"))
    }
}
