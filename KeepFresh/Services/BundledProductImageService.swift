import UIKit

/// Production `ProductImageServiceProtocol`: resolves an item name to a
/// generic picture of that product shipped inside the app (see
/// `ProductCatalog` and `scripts/fetch-item-images.py`). No network, so it's
/// instant, works offline, and always shows the same plain, unbranded image
/// for the same product.
///
/// Returns nil when the name matches no catalog entry, or the entry has no
/// image; the UI then shows the category icon (`CategoryIcon`).
final class BundledProductImageService: ProductImageServiceProtocol {

    private let catalog: ProductCatalog
    private let loadImage: (String) -> Data?

    /// `loadImage` turns an asset name into image bytes; injectable so tests
    /// don't depend on the asset catalog's contents.
    init(
        catalog: ProductCatalog = BundledProductImageService.loadBundledCatalog(),
        loadImage: @escaping (String) -> Data? = { UIImage(named: $0)?.pngData() }
    ) {
        self.catalog = catalog
        self.loadImage = loadImage
    }

    func imageData(forProductNamed name: String) async -> Data? {
        guard let assetName = catalog.match(name)?.image else { return nil }
        return loadImage(assetName)
    }

    /// The catalog bundled as the `ItemCatalog` data asset. An unreadable
    /// asset is a build problem, not a user one: assert in debug, and fall
    /// back to an empty catalog (category icons only) in release.
    static func loadBundledCatalog() -> ProductCatalog {
        guard let asset = NSDataAsset(name: "ItemCatalog"),
              let catalog = try? ProductCatalog(jsonData: asset.data)
        else {
            assertionFailure("ItemCatalog data asset is missing or malformed")
            return ProductCatalog(entries: [])
        }
        return catalog
    }
}
