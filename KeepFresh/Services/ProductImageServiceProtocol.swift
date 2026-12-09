import Foundation

/// Abstraction over "find a relevant product photo for this item" — the seam
/// between `ItemEditorViewModel` and whatever image source actually backs it,
/// mirroring how `AuthServiceProtocol`, `ItemRepository`, and
/// `NotificationServiceProtocol` already isolate their own concerns.
///
/// Deliberately returns `Data?` and never throws: a missing photo is not a
/// user-facing error. When the lookup finds nothing (no match, offline, a
/// timeout, a decode failure), the caller simply leaves the item without a
/// photo and the UI falls back to the generic per-category SF Symbol (see
/// `CategoryIcon`). Keeping the failure mode as "just nil" means the save
/// path never has to surface a second, photo-specific error surface.
protocol ProductImageServiceProtocol {
    /// Best-effort product photo bytes (JPEG/PNG) for a product name, or nil
    /// if none could be fetched. Implementations should apply their own
    /// timeout so a slow network can't stall an item save indefinitely.
    func imageData(forProductNamed name: String) async -> Data?
}
