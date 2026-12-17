import SwiftData
import XCTest
@testable import KeepFresh

/// Exercises `InMemoryItemRepository` against the `ItemRepository` contract
/// itself — every assertion here is really a statement about what any
/// conformer (including `SwiftDataItemRepository`) is expected to do, even
/// though only the in-memory fake is practical to unit test without a real
/// SwiftData store.
final class ItemRepositoryTests: XCTestCase {

    private func makeItem(name: String = "Milk", category: String = "Dairy", daysFromNow: Int) -> Item {
        Item(name: name, category: category, expiryDate: Date().addingTimeInterval(TimeInterval(daysFromNow) * 86_400))
    }

    func test_fetchAll_startsEmpty() async throws {
        let repository = InMemoryItemRepository()
        let items = try await repository.fetchAll()
        XCTAssertTrue(items.isEmpty)
    }

    func test_save_thenFetchAll_returnsTheSavedItem() async throws {
        let repository = InMemoryItemRepository()
        let item = makeItem(daysFromNow: 3)
        try await repository.save(item)
        let items = try await repository.fetchAll()
        XCTAssertEqual(items, [item])
    }

    func test_save_withAnExistingID_updatesInPlaceRatherThanDuplicating() async throws {
        let repository = InMemoryItemRepository()
        var item = makeItem(daysFromNow: 3)
        try await repository.save(item)

        item.name = "Whole Milk"
        try await repository.save(item)

        let items = try await repository.fetchAll()
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.name, "Whole Milk")
    }

    func test_fetchAll_sortsByExpiryDateAscending() async throws {
        let repository = InMemoryItemRepository()
        let soon = makeItem(name: "Yogurt", daysFromNow: 1)
        let later = makeItem(name: "Cheese", daysFromNow: 10)

        // Saved out of order on purpose — the repository, not save-order,
        // must be what determines fetchAll's ordering.
        try await repository.save(later)
        try await repository.save(soon)

        let items = try await repository.fetchAll()
        XCTAssertEqual(items.map(\.name), ["Yogurt", "Cheese"])
    }

    func test_item_returnsTheMatchingItemByID() async throws {
        let repository = InMemoryItemRepository()
        let item = makeItem(daysFromNow: 3)
        try await repository.save(item)

        let fetched = try await repository.item(id: item.id)
        XCTAssertEqual(fetched, item)
    }

    func test_item_returnsNilForAnUnknownID() async throws {
        let repository = InMemoryItemRepository()
        let fetched = try await repository.item(id: UUID())
        XCTAssertNil(fetched)
    }

    func test_delete_removesTheItem() async throws {
        let repository = InMemoryItemRepository()
        let item = makeItem(daysFromNow: 3)
        try await repository.save(item)

        try await repository.delete(id: item.id)

        let items = try await repository.fetchAll()
        XCTAssertTrue(items.isEmpty)
    }

    func test_delete_withAnUnknownID_doesNotThrow() async throws {
        let repository = InMemoryItemRepository()
        try await repository.delete(id: UUID())
        // Reaching this line without throwing is the assertion — deleting
        // something that's already gone isn't an error, per the protocol's
        // documented contract.
    }

    func test_deleteAll_removesEveryItem() async throws {
        let repository = InMemoryItemRepository(seedItems: [makeItem(daysFromNow: 1), makeItem(daysFromNow: 5)])
        try await repository.deleteAll()
        let items = try await repository.fetchAll()
        XCTAssertTrue(items.isEmpty)
    }

    /// Runs the real SwiftData path against an in-memory store, since
    /// `delete(model:)` is a batch delete the fake can't vouch for.
    @MainActor
    func test_swiftData_deleteAll_removesEveryItem() async throws {
        let container = try ModelContainer(
            for: ItemEntity.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let repository = SwiftDataItemRepository(modelContext: container.mainContext)
        try await repository.save(makeItem(name: "Milk", daysFromNow: 1))
        try await repository.save(makeItem(name: "Eggs", daysFromNow: 4))

        try await repository.deleteAll()

        let items = try await repository.fetchAll()
        XCTAssertTrue(items.isEmpty)
        try await repository.deleteAll() // nothing left: still fine
    }

    func test_seedItems_areAvailableImmediately() async throws {
        let seed = makeItem(name: "Butter", daysFromNow: 5)
        let repository = InMemoryItemRepository(seedItems: [seed])
        let items = try await repository.fetchAll()
        XCTAssertEqual(items, [seed])
    }

    // MARK: - ItemEntity mapping

    /// `SwiftDataItemRepository` can't be exercised without a real store, but
    /// its Item<->ItemEntity mapping is pure and testable on its own — this
    /// guards that the new `imageData` field survives the round trip (and
    /// stays nil when absent).
    func test_itemEntity_roundTrip_preservesImageData() throws {
        let photo = Data([0xFF, 0xD8, 0xFF])
        var item = makeItem(daysFromNow: 3)
        item.imageData = photo

        XCTAssertEqual(ItemEntity(item: item).asItem().imageData, photo)
        XCTAssertNil(ItemEntity(item: makeItem(daysFromNow: 3)).asItem().imageData)
    }

    func test_itemEntity_roundTrip_preservesUserPhotoFlag() throws {
        var item = makeItem(daysFromNow: 3)
        item.imageData = Data([0xFF, 0xD8, 0xFF])
        item.hasUserPhoto = true

        XCTAssertTrue(ItemEntity(item: item).asItem().hasUserPhoto)
        XCTAssertFalse(ItemEntity(item: makeItem(daysFromNow: 3)).asItem().hasUserPhoto)
    }

    func test_itemEntity_roundTrip_preservesOpenedInfo() throws {
        var item = makeItem(daysFromNow: 30)
        let openedAt = Date(timeIntervalSince1970: 1_800_000_000)
        item.openedAt = openedAt
        item.openedShelfLifeDays = 5

        let restored = ItemEntity(item: item).asItem()
        XCTAssertEqual(restored.openedAt, openedAt)
        XCTAssertEqual(restored.openedShelfLifeDays, 5)

        let sealed = ItemEntity(item: makeItem(daysFromNow: 3)).asItem()
        XCTAssertNil(sealed.openedAt)
        XCTAssertNil(sealed.openedShelfLifeDays)
    }

    func test_itemEntity_savedBeforeUserPhotoFlag_readsAsAutomaticPhoto() throws {
        let entity = ItemEntity(item: makeItem(daysFromNow: 3))
        entity.hasUserPhoto = nil // a row written before the field existed

        XCTAssertFalse(entity.asItem().hasUserPhoto)
    }
}
