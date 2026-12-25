import XCTest
@testable import KeepFresh

final class LabelScanMergerTests: XCTestCase {

    private let rules = LabelScanResult(
        name: "Farmhouse",
        category: "Snacks",
        size: PackageSize(quantity: 500, unit: .gram),
        expiry: ExpiryDateReading(date: Date(timeIntervalSince1970: 1_900_000_000), alternative: nil, isPast: false)
    )

    func test_noSuggestion_isTheRulesReading() {
        XCTAssertEqual(LabelScanMerger.merge(rules: rules, suggestion: nil), rules)
    }

    func test_suggestion_replacesNameAndCategoryOnly() {
        let merged = LabelScanMerger.merge(rules: rules, suggestion: .init(name: "Greek Yogurt", category: "Dairy"))
        XCTAssertEqual(merged.name, "Greek Yogurt")
        XCTAssertEqual(merged.category, "Dairy")
        XCTAssertEqual(merged.size, rules.size)
        XCTAssertEqual(merged.expiry, rules.expiry)
    }

    func test_modelName_isMarkedAsModel() {
        XCTAssertEqual(LabelScanMerger.merge(rules: rules, suggestion: .init(name: "Greek Yogurt", category: nil)).nameSource, .model)
    }

    func test_catalogMatch_isKeptOverModel() {
        var catalogRules = rules
        catalogRules.name = "Milk"
        catalogRules.nameSource = .catalog
        catalogRules.category = "Dairy"
        let merged = LabelScanMerger.merge(rules: catalogRules, suggestion: .init(name: "Oat Drink", category: "Drinks"))
        XCTAssertEqual(merged, catalogRules)
    }

    func test_catalogWord_givesWayToModelName() {
        var catalogWordRules = rules
        catalogWordRules.name = "Salsa"
        catalogWordRules.nameSource = .catalogWord
        catalogWordRules.category = "Pantry"
        let merged = LabelScanMerger.merge(rules: catalogWordRules, suggestion: .init(name: "Soy Sauce", category: "Pantry"))
        XCTAssertEqual(merged.name, "Soy Sauce")
        XCTAssertEqual(merged.nameSource, .model)
        XCTAssertEqual(merged.category, "Pantry")
    }

    /// The category came with the overruled catalog product ("Beef Steak"
    /// on vegan steaks), so it goes too.
    func test_catalogWordCategory_droppedWhenModelGaveNone() {
        var catalogWordRules = rules
        catalogWordRules.name = "Beef Steak"
        catalogWordRules.nameSource = .catalogWord
        catalogWordRules.category = "Meat & Seafood"
        let merged = LabelScanMerger.merge(rules: catalogWordRules, suggestion: .init(name: "Happyvore", category: nil))
        XCTAssertEqual(merged.name, "Happyvore")
        XCTAssertNil(merged.category)
    }

    func test_catalogWord_keptWithoutModelName() {
        var catalogWordRules = rules
        catalogWordRules.nameSource = .catalogWord
        XCTAssertEqual(LabelScanMerger.merge(rules: catalogWordRules, suggestion: .init(name: nil, category: "Dairy")), catalogWordRules)
    }

    func test_emptyOrBlankName_keepsRulesName() {
        XCTAssertEqual(LabelScanMerger.merge(rules: rules, suggestion: .init(name: nil, category: nil)).name, "Farmhouse")
        XCTAssertEqual(LabelScanMerger.merge(rules: rules, suggestion: .init(name: "  ", category: nil)).name, "Farmhouse")
        XCTAssertEqual(LabelScanMerger.merge(rules: rules, suggestion: .init(name: "500", category: nil)).name, "Farmhouse")
    }

    func test_overlongName_keepsRulesName() {
        let long = String(repeating: "Yogurt ", count: 10)
        XCTAssertEqual(LabelScanMerger.merge(rules: rules, suggestion: .init(name: long, category: nil)).name, "Farmhouse")
    }

    func test_nameIsTrimmed() {
        XCTAssertEqual(LabelScanMerger.merge(rules: rules, suggestion: .init(name: " Whole Milk\n", category: nil)).name, "Whole Milk")
    }

    func test_categoryNotAPreset_keepsRulesCategory() {
        XCTAssertEqual(LabelScanMerger.merge(rules: rules, suggestion: .init(name: "Yogurt", category: "Yogurts")).category, "Snacks")
    }

    func test_categoryMatchedToPresetSpelling() {
        XCTAssertEqual(LabelScanMerger.merge(rules: rules, suggestion: .init(name: "Prawns", category: "meat & seafood")).category, "Meat & Seafood")
    }

    /// Seen with the real model on a date-only label: no name, but a
    /// guessed category.
    func test_categoryWithoutName_isIgnored() {
        let backOfPack = LabelScanResult(expiry: rules.expiry)
        XCTAssertEqual(LabelScanMerger.merge(rules: backOfPack, suggestion: .init(name: "", category: "Household")), backOfPack)
    }

    func test_modelNameWithRulesCategory_whenModelGaveNoCategory() {
        let merged = LabelScanMerger.merge(rules: rules, suggestion: .init(name: "Greek Yogurt", category: nil))
        XCTAssertEqual(merged.name, "Greek Yogurt")
        XCTAssertEqual(merged.category, "Snacks")
    }
}
