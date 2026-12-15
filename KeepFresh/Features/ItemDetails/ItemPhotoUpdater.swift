import Foundation

/// Saves a photo change made straight from Item Details, without going
/// through the full editor. UIKit-free so the rules are unit-tested.
///
/// Same rules as `ItemEditorViewModel`: a user photo wins while it's set;
/// removing it brings back the automatic catalog picture for the item's
/// current name, or nothing (so the category icon shows). A photo change
/// never touches the expiry date, so reminders are left alone.
@MainActor
struct ItemPhotoUpdater {
    let itemRepository: ItemRepository
    let productImageService: ProductImageServiceProtocol

    /// Stores `data` (already shrunk by `ItemPhotoProcessor`) as the item's
    /// own photo and returns the saved item.
    func setUserPhoto(_ data: Data, on item: Item, now: Date = Date()) async throws -> Item {
        var updated = item
        updated.imageData = data
        updated.hasUserPhoto = true
        updated.updatedAt = now
        try await itemRepository.save(updated)
        return updated
    }

    /// Drops the user's photo and falls back to the automatic picture.
    func removeUserPhoto(from item: Item, now: Date = Date()) async throws -> Item {
        var updated = item
        let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.imageData = name.isEmpty ? nil : await productImageService.imageData(forProductNamed: name)
        updated.hasUserPhoto = false
        updated.updatedAt = now
        try await itemRepository.save(updated)
        return updated
    }
}
