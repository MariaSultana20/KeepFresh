import XCTest
@testable import KeepFresh

/// Exercises `OpenFoodFactsImageService`'s pure, network-free helpers — URL
/// construction and search-response parsing — so the fragile part (decoding a
/// third-party JSON shape and picking the right photo URL) is locked down
/// without ever hitting the live Open Food Facts API from a unit test.
final class OpenFoodFactsImageServiceTests: XCTestCase {

    // MARK: - searchURL

    func test_searchURL_encodesNameAndRequestsASingleResult() throws {
        let url = try XCTUnwrap(OpenFoodFactsImageService.searchURL(for: "Greek Yogurt"))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items = try XCTUnwrap(components.queryItems)

        XCTAssertEqual(components.host, "world.openfoodfacts.org")
        XCTAssertEqual(items.first { $0.name == "search_terms" }?.value, "Greek Yogurt")
        XCTAssertEqual(items.first { $0.name == "page_size" }?.value, "1")
        XCTAssertEqual(items.first { $0.name == "json" }?.value, "1")
    }

    // MARK: - firstImageURL

    func test_firstImageURL_prefersFrontImage() throws {
        let json = Data("""
        { "products": [
            { "image_front_small_url": "https://images.openfoodfacts.org/front.jpg",
              "image_small_url": "https://images.openfoodfacts.org/generic.jpg" }
        ] }
        """.utf8)

        let url = OpenFoodFactsImageService.firstImageURL(fromSearchJSON: json)
        XCTAssertEqual(url?.absoluteString, "https://images.openfoodfacts.org/front.jpg")
    }

    func test_firstImageURL_fallsBackToGenericImage() throws {
        let json = Data("""
        { "products": [ { "image_small_url": "https://images.openfoodfacts.org/generic.jpg" } ] }
        """.utf8)

        let url = OpenFoodFactsImageService.firstImageURL(fromSearchJSON: json)
        XCTAssertEqual(url?.absoluteString, "https://images.openfoodfacts.org/generic.jpg")
    }

    func test_firstImageURL_noProducts_isNil() {
        let json = Data(#"{ "products": [] }"#.utf8)
        XCTAssertNil(OpenFoodFactsImageService.firstImageURL(fromSearchJSON: json))
    }

    func test_firstImageURL_productWithoutAnyImage_isNil() {
        let json = Data(#"{ "products": [ { "product_name": "Mystery" } ] }"#.utf8)
        XCTAssertNil(OpenFoodFactsImageService.firstImageURL(fromSearchJSON: json))
    }

    func test_firstImageURL_malformedJSON_isNil() {
        let json = Data("not json at all".utf8)
        XCTAssertNil(OpenFoodFactsImageService.firstImageURL(fromSearchJSON: json))
    }
}
