import SwiftData
import XCTest
@testable import KeepFresh

@MainActor
final class ShoppingListServiceTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeService(
        seed: [ShoppingListItem] = [], center: NotificationCenter = NotificationCenter()
    ) -> (ShoppingListService, InMemoryShoppingListRepository) {
        let repository = InMemoryShoppingListRepository(seedItems: seed)
        return (ShoppingListService(repository: repository, notificationCenter: center, now: { self.now }), repository)
    }

    func test_add_newName_addsTrimmedLine() async throws {
        let (service, repository) = makeService()

        let result = try await service.add(name: "  Milk ", quantity: 2, unit: .liter)

        guard case .added(let item) = result else { return XCTFail("expected .added, got \(result)") }
        XCTAssertEqual(item.name, "Milk")
        XCTAssertEqual(item.nameKey, "milk")
        XCTAssertEqual(item.amountText, "2 L")
        XCTAssertEqual(item.createdAt, now)
        let stored = try await repository.allItems()
        XCTAssertEqual(stored, [item])
    }

    func test_add_emptyName_throws() async {
        let (service, _) = makeService()
        do {
            try await service.add(name: "   ")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? ShoppingListError, .emptyName)
        }
    }

    func test_add_sameNameSameUnit_raisesQuantity() async throws {
        let (service, repository) = makeService(seed: [ShoppingListItem(name: "Milk", quantity: 1, unit: .liter)])

        let result = try await service.add(name: "milk", quantity: 2, unit: .liter)

        guard case .merged(let item) = result else { return XCTFail("expected .merged, got \(result)") }
        XCTAssertEqual(item.quantity, 3)
        let count = try await repository.allItems().count
        XCTAssertEqual(count, 1)
    }

    func test_add_sameNameDifferentUnit_addsSeparateLine() async throws {
        let (service, repository) = makeService(seed: [ShoppingListItem(name: "Milk", quantity: 1, unit: .liter)])

        let result = try await service.add(name: "Milk", quantity: 2, unit: .piece)

        guard case .added = result else { return XCTFail("expected .added, got \(result)") }
        let count = try await repository.allItems().count
        XCTAssertEqual(count, 2)
    }

    func test_add_noAmount_whenAlreadyListed_changesNothing() async throws {
        let existing = ShoppingListItem(name: "Bread", quantity: 1, unit: .piece)
        let (service, repository) = makeService(seed: [existing])

        let result = try await service.add(name: "BREAD")

        XCTAssertEqual(result, .alreadyOnList(existing))
        let stored = try await repository.allItems()
        XCTAssertEqual(stored, [existing])
    }

    func test_add_amountToLineWithoutAmount_setsIt() async throws {
        let (service, _) = makeService(seed: [ShoppingListItem(name: "Eggs")])

        let result = try await service.add(name: "Eggs", quantity: 12, unit: .piece)

        guard case .merged(let item) = result else { return XCTFail("expected .merged, got \(result)") }
        XCTAssertEqual(item.amountText, "12 pcs")
    }

    func test_add_checkedLineWithSameName_isNotMerged() async throws {
        let inCart = ShoppingListItem(name: "Milk", quantity: 1, unit: .liter, isChecked: true, checkedAt: now)
        let (service, repository) = makeService(seed: [inCart])

        let result = try await service.add(name: "Milk", quantity: 1, unit: .liter)

        guard case .added = result else { return XCTFail("expected .added, got \(result)") }
        let stored = try await repository.allItems()
        XCTAssertTrue(stored.contains(inCart))
    }

    func test_addItem_copiesNameCategoryAndAmount() async throws {
        let (service, _) = makeService()
        let item = Item(name: "Greek Yogurt", category: "Dairy", quantity: 500, unit: .gram, expiryDate: now)

        let result = try await service.add(item)

        XCTAssertEqual(result.item.name, "Greek Yogurt")
        XCTAssertEqual(result.item.category, "Dairy")
        XCTAssertEqual(result.item.amountText, "500 g")
    }

    func test_setChecked_setsAndClearsCheckedAt() async throws {
        let line = ShoppingListItem(name: "Milk")
        let (service, repository) = makeService(seed: [line])

        try await service.setChecked(true, for: line)
        var stored = try await repository.allItems()
        XCTAssertEqual(stored.first?.isChecked, true)
        XCTAssertEqual(stored.first?.checkedAt, now)

        try await service.setChecked(false, for: stored[0])
        stored = try await repository.allItems()
        XCTAssertEqual(stored.first?.isChecked, false)
        XCTAssertNil(stored.first?.checkedAt)
    }

    func test_update_renamesAndDropsZeroAmount() async throws {
        var line = ShoppingListItem(name: "Milk", quantity: 1, unit: .liter)
        let (service, repository) = makeService(seed: [line])
        line.name = " Oat Milk "
        line.quantity = 0

        try await service.update(line)

        let stored = try await repository.allItems()
        XCTAssertEqual(stored.first?.name, "Oat Milk")
        XCTAssertEqual(stored.first?.nameKey, "oat milk")
        XCTAssertNil(stored.first?.quantity)
        XCTAssertNil(stored.first?.unit)
    }

    func test_clearChecked_removesOnlyCheckedLines() async throws {
        let toBuy = ShoppingListItem(name: "Bread")
        let inCart = ShoppingListItem(name: "Milk", isChecked: true)
        let (service, repository) = makeService(seed: [toBuy, inCart])

        try await service.clearChecked()

        let stored = try await repository.allItems()
        XCTAssertEqual(stored, [toBuy])
    }

    func test_changes_postNotification() async throws {
        let center = NotificationCenter()
        let (service, _) = makeService(center: center)
        let posted = expectation(forNotification: .shoppingListDidChange, object: service, notificationCenter: center)

        try await service.add(name: "Milk")

        await fulfillment(of: [posted], timeout: 1)
    }

    // MARK: SwiftData

    func test_swiftData_roundTripsUpdatesAndDeletes() async throws {
        let container = try ModelContainer(
            for: ShoppingListItemEntity.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let repository = SwiftDataShoppingListRepository(modelContext: container.mainContext)
        var line = ShoppingListItem(name: "Milk", category: "Dairy", quantity: 2, unit: .liter, createdAt: now)
        let other = ShoppingListItem(name: "Bread", createdAt: now)

        try await repository.save(line)
        try await repository.save(other)
        line.isChecked = true
        line.checkedAt = now
        try await repository.save(line)

        var stored = try await repository.allItems().sorted { $0.name < $1.name }
        XCTAssertEqual(stored, [other, line])

        try await repository.delete(ids: [other.id])
        stored = try await repository.allItems()
        XCTAssertEqual(stored, [line])

        try await repository.deleteAll()
        stored = try await repository.allItems()
        XCTAssertTrue(stored.isEmpty)
    }
}
