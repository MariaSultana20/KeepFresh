import XCTest
@testable import KeepFresh

@MainActor
final class ShoppingRestockFlowTests: XCTestCase {

    private func makeFlow(_ lines: [ShoppingListItem], seed: [ShoppingListItem]? = nil)
        -> (ShoppingRestockFlow, ShoppingListService) {
        let service = ShoppingListService(
            repository: InMemoryShoppingListRepository(seedItems: seed ?? lines),
            notificationCenter: NotificationCenter()
        )
        return (ShoppingRestockFlow(lines: lines, service: service), service)
    }

    func test_savingEachLine_removesItFromTheList() async throws {
        let milk = ShoppingListItem(name: "Milk", isChecked: true)
        let eggs = ShoppingListItem(name: "Eggs", isChecked: true)
        let bread = ShoppingListItem(name: "Bread")
        let (flow, service) = makeFlow([milk, eggs], seed: [milk, eggs, bread])

        XCTAssertEqual(flow.next(), milk)
        try await flow.didSaveCurrent()
        XCTAssertEqual(flow.next(), eggs)
        try await flow.didSaveCurrent()
        XCTAssertNil(flow.next())

        let remaining = try await service.items()
        XCTAssertEqual(remaining.map(\.name), ["Bread"])
        XCTAssertEqual(flow.summary, "2 items added to KeepFresh")
    }

    func test_cancel_stopsAndKeepsTheRest() async throws {
        let milk = ShoppingListItem(name: "Milk", isChecked: true)
        let eggs = ShoppingListItem(name: "Eggs", isChecked: true)
        let (flow, service) = makeFlow([milk, eggs])

        _ = flow.next()
        flow.stop()

        XCTAssertNil(flow.next())
        XCTAssertNil(flow.summary)
        let remaining = try await service.items()
        XCTAssertEqual(Set(remaining.map(\.name)), ["Milk", "Eggs"])
    }

    func test_prefill_fromLine() {
        let line = ShoppingListItem(name: "Milk", category: "Dairy", quantity: 2, unit: .liter)
        let prefill = ItemPrefill(shoppingLine: line, defaultUnit: .piece)
        XCTAssertEqual(prefill.name, "Milk")
        XCTAssertEqual(prefill.category, "Dairy")
        XCTAssertEqual(prefill.quantity, 2)
        XCTAssertEqual(prefill.unit, .liter)

        let bare = ItemPrefill(shoppingLine: ShoppingListItem(name: "Bread"), defaultUnit: .gram)
        XCTAssertEqual(bare.category, "")
        XCTAssertEqual(bare.quantity, 1)
        XCTAssertEqual(bare.unit, .gram)
    }
}
