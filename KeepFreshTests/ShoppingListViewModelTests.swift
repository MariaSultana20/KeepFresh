import XCTest
@testable import KeepFresh

@MainActor
final class ShoppingListViewModelTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeViewModel(_ seed: [ShoppingListItem]) async throws -> ShoppingListViewModel {
        let service = ShoppingListService(
            repository: InMemoryShoppingListRepository(seedItems: seed),
            notificationCenter: NotificationCenter(), now: { self.now }
        )
        let viewModel = ShoppingListViewModel(service: service)
        try await viewModel.load()
        return viewModel
    }

    func test_sections_splitToBuyAndInCart_inOrder() async throws {
        let bread = ShoppingListItem(name: "Bread", createdAt: now)
        let milk = ShoppingListItem(name: "Milk", createdAt: now.addingTimeInterval(60))
        let eggs = ShoppingListItem(name: "Eggs", isChecked: true, createdAt: now, checkedAt: now)
        let rice = ShoppingListItem(name: "Rice", isChecked: true, createdAt: now, checkedAt: now.addingTimeInterval(60))
        let viewModel = try await makeViewModel([milk, rice, bread, eggs])

        XCTAssertEqual(viewModel.sections.map(\.id), [.toBuy, .inCart])
        XCTAssertEqual(viewModel.toBuy.map(\.name), ["Bread", "Milk"])
        XCTAssertEqual(viewModel.inCart.map(\.name), ["Rice", "Eggs"])
        XCTAssertEqual(viewModel.badgeValue, "2")
    }

    func test_sections_leaveOutEmptySections() async throws {
        let viewModel = try await makeViewModel([ShoppingListItem(name: "Milk", isChecked: true, checkedAt: now)])

        XCTAssertEqual(viewModel.sections.map(\.id), [.inCart])
        XCTAssertNil(viewModel.badgeValue)
    }

    func test_shareText_listsAmountsToBuyFirst() async throws {
        let viewModel = try await makeViewModel([
            ShoppingListItem(name: "Milk", quantity: 2, unit: .liter, createdAt: now),
            ShoppingListItem(name: "Bread", createdAt: now.addingTimeInterval(1)),
            ShoppingListItem(name: "Eggs", isChecked: true, checkedAt: now),
        ])

        XCTAssertEqual(viewModel.shareText, "• Milk (2 L)\n• Bread\n• Eggs")
    }

    func test_shareText_isNilWhenEmpty() async throws {
        let viewModel = try await makeViewModel([])
        XCTAssertNil(viewModel.shareText)
        XCTAssertTrue(viewModel.isEmpty)
    }

    func test_add_duplicateReturnsMessage() async throws {
        let viewModel = try await makeViewModel([ShoppingListItem(name: "Milk")])

        let message = try await viewModel.add(text: "milk")
        let newMessage = try await viewModel.add(text: "Bread")

        XCTAssertEqual(message, "Milk is already on your list")
        XCTAssertNil(newMessage)
        XCTAssertEqual(viewModel.items.count, 2)
    }

    func test_toggle_movesBetweenSections() async throws {
        let milk = ShoppingListItem(name: "Milk")
        let viewModel = try await makeViewModel([milk])

        try await viewModel.toggle(id: milk.id)
        XCTAssertEqual(viewModel.inCart.map(\.id), [milk.id])

        try await viewModel.toggle(id: milk.id)
        XCTAssertEqual(viewModel.toBuy.map(\.id), [milk.id])
    }

    func test_clearChecked_keepsToBuy() async throws {
        let viewModel = try await makeViewModel([
            ShoppingListItem(name: "Milk"), ShoppingListItem(name: "Eggs", isChecked: true),
        ])

        try await viewModel.clearChecked()

        XCTAssertEqual(viewModel.items.map(\.name), ["Milk"])
        XCTAssertFalse(viewModel.hasChecked)
    }

    func test_accessibilityLabel_includesAmountAndCartState() async throws {
        let viewModel = try await makeViewModel([])
        let line = ShoppingListItem(name: "Milk", quantity: 2, unit: .liter, isChecked: true)
        XCTAssertEqual(viewModel.accessibilityLabel(for: line), "Milk, 2 L, in cart")
    }

    func test_parseQuantity() {
        let us = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")
        XCTAssertEqual(ShoppingListViewModel.parseQuantity("  ", locale: us), .init(value: nil))
        XCTAssertEqual(ShoppingListViewModel.parseQuantity("1.5", locale: us), .init(value: 1.5))
        XCTAssertEqual(ShoppingListViewModel.parseQuantity("1,5", locale: de), .init(value: 1.5))
        XCTAssertNil(ShoppingListViewModel.parseQuantity("0", locale: us))
        XCTAssertNil(ShoppingListViewModel.parseQuantity("lots", locale: us))
    }
}
