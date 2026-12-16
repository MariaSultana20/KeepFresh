import XCTest
@testable import KeepFresh

final class OpenedShelfLifeTests: XCTestCase {

    private let catalog = ProductCatalog(entries: [
        .init(id: "milk", name: "Milk", category: "Dairy", synonyms: ["whole milk"], image: nil, openedDays: 7),
        .init(id: "jam", name: "Jam", category: "Pantry", synonyms: [], image: nil, openedDays: 30),
        .init(id: "cheese", name: "Cheese", category: "Dairy", synonyms: [], image: nil),
    ])

    func test_rememberedDays_winOverCatalog() {
        let shelfLife = OpenedShelfLife(rememberedDays: ["whole milk": 4], catalog: catalog)
        XCTAssertEqual(shelfLife.suggestedDays(forName: "  Whole   MILK", category: "Dairy"), 4)
        XCTAssertEqual(shelfLife.suggestedDays(forName: "Milk", category: "Dairy"), 7, "memory is per name key")
    }

    func test_catalogDays_winOverCategory() {
        let shelfLife = OpenedShelfLife(rememberedDays: [:], catalog: catalog)
        XCTAssertEqual(shelfLife.suggestedDays(forName: "Strawberry jam", category: "Dairy"), 30)
    }

    func test_categoryDefault_whenCatalogHasNoFigure() {
        let shelfLife = OpenedShelfLife(rememberedDays: [:], catalog: catalog)
        XCTAssertEqual(shelfLife.suggestedDays(forName: "Cheese", category: "Dairy"), 5)
        XCTAssertEqual(shelfLife.suggestedDays(forName: "Chicken", category: "Meat & Seafood"), 2)
        XCTAssertEqual(shelfLife.suggestedDays(forName: "Mystery", category: "Household"), OpenedShelfLife.fallbackDays)
    }

    func test_suggestion_isClampedToStepperRange() {
        let shelfLife = OpenedShelfLife(rememberedDays: ["milk": 0, "jam": 9_999], catalog: catalog)
        XCTAssertEqual(shelfLife.suggestedDays(forName: "Milk", category: "Dairy"), 1)
        XCTAssertEqual(shelfLife.suggestedDays(forName: "Jam", category: "Pantry"), 365)
    }

    func test_catalogJSON_decodesOpenedDaysWhenPresent() throws {
        let json = #"{"items":[{"id":"milk","name":"Milk","category":"Dairy","synonyms":[],"image":null,"openedDays":7},"#
            + #"{"id":"salt","name":"Salt","category":"Pantry","synonyms":[],"image":null}]}"#
        let catalog = try ProductCatalog(jsonData: Data(json.utf8))
        XCTAssertEqual(catalog.match("milk")?.openedDays, 7)
        XCTAssertNil(catalog.match("salt")?.openedDays)
    }

    func test_bundledCatalog_hasOpenedDaysForCommonFoods() {
        let catalog = BundledProductImageService.loadBundledCatalog()
        XCTAssertEqual(catalog.match("Milk")?.openedDays, 7)
        XCTAssertEqual(catalog.match("Tomato Ketchup")?.openedDays, 180)
        XCTAssertNil(catalog.match("Shampoo")?.openedDays)
    }

    func test_settingsSavedBeforeOpenedDays_decodeWithEmptyMemory() throws {
        let old = #"{"defaultReminderDaysBefore":3}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(old.utf8))
        XCTAssertEqual(settings.openedDaysByNameKey, [:])
        XCTAssertEqual(settings.defaultReminderDaysBefore, 3)

        var changed = AppSettings()
        changed.openedDaysByNameKey = ["milk": 4]
        let roundTrip = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(changed))
        XCTAssertEqual(roundTrip.openedDaysByNameKey, ["milk": 4])
    }
}
