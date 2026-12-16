import XCTest
@testable import KeepFresh

@MainActor
final class CategoryPickerViewModelTests: XCTestCase {

    private func makeViewModel(categories: [String] = [], selected: String = "") async throws -> CategoryPickerViewModel {
        let items = categories.map { Item(name: "Thing", category: $0, expiryDate: Date()) }
        let viewModel = CategoryPickerViewModel(
            itemRepository: InMemoryItemRepository(seedItems: items), selectedCategory: selected
        )
        try await viewModel.load()
        return viewModel
    }

    func test_emptyQuery_listsAllPresetsAndCustomCategories() async throws {
        let viewModel = try await makeViewModel(categories: ["Spices", "Dairy"])
        let results = viewModel.results(for: "  ")
        XCTAssertEqual(results.suggested, CategoryIcon.presetCategories)
        XCTAssertEqual(results.custom, ["Spices"])
        XCTAssertNil(results.createOption)
    }

    func test_presetsAreNotRepeatedAsCustomCategories() async throws {
        let viewModel = try await makeViewModel(categories: ["dairy", " Frozen "])
        XCTAssertEqual(viewModel.customCategories, [])
    }

    func test_customCategories_dedupedIgnoringCaseAndSorted() async throws {
        let viewModel = try await makeViewModel(categories: ["spices", "Garden", "Spices", "  "])
        XCTAssertEqual(viewModel.customCategories, ["Garden", "spices"])
    }

    func test_customCategories_includeTheCurrentUnsavedSelection() async throws {
        let viewModel = try await makeViewModel(categories: [], selected: "Garden")
        XCTAssertEqual(viewModel.customCategories, ["Garden"])
    }

    func test_query_filtersPresetsByName() async throws {
        let viewModel = try await makeViewModel()
        XCTAssertEqual(viewModel.results(for: "mea").suggested, ["Meat & Seafood"])
    }

    func test_query_matchesPresetByAlias() async throws {
        let viewModel = try await makeViewModel()
        let results = viewModel.results(for: "drinks")
        XCTAssertEqual(results.suggested, ["Beverages"])
        // Steer to the preset instead of creating a near-duplicate.
        XCTAssertNil(results.createOption)
    }

    func test_query_withNoMatch_offersToCreateTrimmedText() async throws {
        let viewModel = try await makeViewModel()
        let results = viewModel.results(for: "  Spices ")
        XCTAssertEqual(results.createOption, "Spices")
        XCTAssertEqual(results.suggested, [])
        XCTAssertEqual(results.custom, [])
    }

    func test_query_matchingPresetIgnoringCase_offersNoCreate() async throws {
        let viewModel = try await makeViewModel()
        let results = viewModel.results(for: "dairy")
        XCTAssertNil(results.createOption)
        XCTAssertEqual(results.suggested, ["Dairy"])
    }

    func test_query_matchingCustomCategoryIgnoringCase_offersNoCreate() async throws {
        let viewModel = try await makeViewModel(categories: ["Spices"])
        let results = viewModel.results(for: "SPICES")
        XCTAssertNil(results.createOption)
        XCTAssertEqual(results.custom, ["Spices"])
    }

    func test_isSelected_ignoresCase() async throws {
        let viewModel = try await makeViewModel(selected: "dairy")
        XCTAssertTrue(viewModel.isSelected("Dairy"))
        XCTAssertFalse(viewModel.isSelected("Frozen"))
    }

    func test_load_propagatesRepositoryErrors() async {
        let viewModel = CategoryPickerViewModel(itemRepository: FailingItemRepository(), selectedCategory: "")
        do {
            try await viewModel.load()
            XCTFail("Expected load to throw")
        } catch {
            // Presets still work without the saved items.
            XCTAssertEqual(viewModel.results(for: "").suggested, CategoryIcon.presetCategories)
        }
    }
}

private struct FailingItemRepository: ItemRepository {
    struct Failure: Error {}
    func fetchAll() async throws -> [Item] { throw Failure() }
    func item(id: UUID) async throws -> Item? { nil }
    func save(_ item: Item) async throws {}
    func deleteAll() async throws {}
    func delete(id: UUID) async throws {}
}
