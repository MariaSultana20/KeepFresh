import XCTest
@testable import KeepFresh

@MainActor
final class ItemPhotoUpdaterTests: XCTestCase {

    private let userPhoto = Data([0xFF, 0xD8, 0x01])
    private let catalogPhoto = Data([0xCA, 0x7A])

    private func makeItem(name: String = "Fresh Milk", imageData: Data? = nil, hasUserPhoto: Bool = false) -> Item {
        Item(
            name: name, category: "Dairy", quantity: 1, unit: .liter, purchaseDate: nil,
            expiryDate: Date().addingTimeInterval(5 * 86_400), reminderDaysBefore: 1,
            imageData: imageData, hasUserPhoto: hasUserPhoto
        )
    }

    func test_setUserPhoto_savesPhotoAsUsersOwn() async throws {
        let repository = InMemoryItemRepository()
        let images = InMemoryProductImageService(stubbedImageData: catalogPhoto)
        let item = makeItem(imageData: catalogPhoto)
        try await repository.save(item)

        let updated = try await ItemPhotoUpdater(itemRepository: repository, productImageService: images)
            .setUserPhoto(userPhoto, on: item)

        XCTAssertEqual(updated.imageData, userPhoto)
        XCTAssertTrue(updated.hasUserPhoto)
        let stored = try await repository.item(id: item.id)
        XCTAssertEqual(stored?.imageData, userPhoto)
        XCTAssertEqual(stored?.hasUserPhoto, true)
        XCTAssertTrue(images.requestedNames.isEmpty)
    }

    func test_removeUserPhoto_restoresCatalogPhotoForCurrentName() async throws {
        let repository = InMemoryItemRepository()
        let images = InMemoryProductImageService(stubbedImageData: catalogPhoto)
        let item = makeItem(name: "  Fresh Milk ", imageData: userPhoto, hasUserPhoto: true)

        let updated = try await ItemPhotoUpdater(itemRepository: repository, productImageService: images)
            .removeUserPhoto(from: item)

        XCTAssertEqual(updated.imageData, catalogPhoto)
        XCTAssertFalse(updated.hasUserPhoto)
        XCTAssertEqual(images.requestedNames, ["Fresh Milk"])
        let stored = try await repository.item(id: item.id)
        XCTAssertEqual(stored?.hasUserPhoto, false)
        XCTAssertEqual(stored?.imageData, catalogPhoto)
    }

    func test_removeUserPhoto_noCatalogMatch_clearsPhotoSoIconShows() async throws {
        let repository = InMemoryItemRepository()
        let item = makeItem(name: "Grandma's Jam", imageData: userPhoto, hasUserPhoto: true)

        let updated = try await ItemPhotoUpdater(itemRepository: repository, productImageService: InMemoryProductImageService())
            .removeUserPhoto(from: item)

        XCTAssertNil(updated.imageData)
        XCTAssertFalse(updated.hasUserPhoto)
    }
}
