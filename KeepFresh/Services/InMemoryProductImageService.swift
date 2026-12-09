import Foundation

/// In-memory fake `ProductImageServiceProtocol` for unit tests, previews, and
/// screenshot mode — resolves to a caller-configured stub (nil by default)
/// without ever touching the network, the same role `InMemoryItemRepository`
/// and `InMemoryNotificationService` play for their own seams.
final class InMemoryProductImageService: ProductImageServiceProtocol {

    /// Returned for every lookup. Leave nil to exercise the "no photo found"
    /// fallback path; set it to simulate a successful fetch.
    var stubbedImageData: Data?

    /// The product names passed to `imageData(forProductNamed:)`, in order —
    /// so tests can assert the service was (or wasn't) consulted.
    private(set) var requestedNames: [String] = []

    init(stubbedImageData: Data? = nil) {
        self.stubbedImageData = stubbedImageData
    }

    func imageData(forProductNamed name: String) async -> Data? {
        requestedNames.append(name)
        return stubbedImageData
    }
}
