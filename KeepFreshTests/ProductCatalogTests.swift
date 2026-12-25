import XCTest
@testable import KeepFresh

final class ProductCatalogTests: XCTestCase {

    private let catalog = ProductCatalog(entries: [
        .init(id: "milk", name: "Milk", category: "Dairy", synonyms: ["whole milk", "skim milk"], image: "Items/milk"),
        .init(id: "chocolate-milk", name: "Chocolate Milk", category: "Dairy", synonyms: [], image: nil),
        .init(id: "sausages", name: "Sausages", category: "Meat & Seafood", synonyms: ["hot dog", "frankfurter"], image: "Items/sausages"),
        .init(id: "jam", name: "Jam", category: "Pantry", synonyms: ["preserves"], image: "Items/jam"),
        .init(id: "candy", name: "Candy", category: "Snacks", synonyms: ["sweets"], image: nil),
        .init(id: "ice-cream", name: "Ice Cream", category: "Frozen", synonyms: [], image: "Items/ice-cream"),
        .init(id: "heavy-cream", name: "Heavy Cream", category: "Dairy", synonyms: ["cream"], image: "Items/heavy-cream"),
    ])

    func testExactNameIgnoringCaseAndSpacing() {
        XCTAssertEqual(catalog.match("  MILK ")?.id, "milk")
    }

    func testSynonymMatches() {
        XCTAssertEqual(catalog.match("Frankfurter")?.id, "sausages")
    }

    func testSingularAndPluralBothMatch() {
        XCTAssertEqual(catalog.match("sausage")?.id, "sausages")
        XCTAssertEqual(catalog.match("hot dogs")?.id, "sausages")
        XCTAssertEqual(catalog.match("candies")?.id, "candy")
    }

    func testFindsProductInsideLongerText() {
        XCTAssertEqual(catalog.match("Organic Whole Milk 1L")?.id, "milk")
        XCTAssertEqual(catalog.match("Strawberry jam 340g")?.id, "jam")
    }

    func testLongestPhraseWins() {
        XCTAssertEqual(catalog.match("chocolate milk")?.id, "chocolate-milk")
        XCTAssertEqual(catalog.match("vanilla ice cream")?.id, "ice-cream")
    }

    func testDetailedMatch_listsTheOtherWords() {
        XCTAssertEqual(catalog.detailedMatch("Organic Whole Milk 1L")?.otherWords, ["organic"])
        XCTAssertEqual(catalog.detailedMatch("Whole Milk")?.otherWords, [])
        XCTAssertEqual(catalog.detailedMatch("Strawberry jam")?.otherWords, ["strawberry"])
        XCTAssertNil(catalog.detailedMatch("Bread"))
    }

    func testNoMatchReturnsNil() {
        XCTAssertNil(catalog.match("Garden hose"))
        XCTAssertNil(catalog.match("500g"))
        XCTAssertNil(catalog.match(""))
    }

    func testDecodesScriptOutput() throws {
        let json = #"{"items":[{"id":"milk","name":"Milk","category":"Dairy","synonyms":[],"image":null}]}"#
        let decoded = try ProductCatalog(jsonData: Data(json.utf8))
        XCTAssertEqual(decoded.match("milk")?.image, nil)
        XCTAssertEqual(decoded.entries.count, 1)
    }

    func testBundledCatalogLoadsAndEveryImageExists() {
        let bundled = BundledProductImageService.loadBundledCatalog()
        XCTAssertGreaterThan(bundled.entries.count, 300)
        for entry in bundled.entries {
            if let image = entry.image {
                XCTAssertNotNil(UIImage(named: image), "Missing image asset \(image)")
            }
        }
    }

    func testBundledServiceReturnsImageOnlyForMatchesWithAnImage() async {
        let service = BundledProductImageService(catalog: catalog, loadImage: { Data($0.utf8) })
        let sausage = await service.imageData(forProductNamed: "hot dogs")
        let chocolateMilk = await service.imageData(forProductNamed: "Chocolate milk")
        let unknown = await service.imageData(forProductNamed: "Garden hose")
        XCTAssertEqual(sausage, Data("Items/sausages".utf8))
        XCTAssertNil(chocolateMilk)
        XCTAssertNil(unknown)
    }
}
