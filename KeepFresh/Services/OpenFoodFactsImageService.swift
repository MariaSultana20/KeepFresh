import Foundation

/// Production `ProductImageServiceProtocol` backed by Open Food Facts
/// (https://world.openfoodfacts.org) — a free, key-less database of packaged
/// products and their photos, a natural fit for an expiry tracker of
/// packaged goods. The flow is two requests: a text search for the product
/// name to resolve a photo URL, then a download of that photo's bytes.
///
/// Everything is best-effort: any failure (no match, non-2xx, timeout, decode
/// error, empty data) resolves to nil so the item simply keeps its category
/// symbol. Response parsing lives in pure `static` helpers so it can be
/// unit-tested against canned JSON without touching the network.
final class OpenFoodFactsImageService: ProductImageServiceProtocol {

    private let session: URLSession
    private let userAgent: String
    private let timeout: TimeInterval

    /// `userAgent` identifies the app per Open Food Facts' usage etiquette
    /// (they ask API clients to send a descriptive User-Agent). `timeout`
    /// caps each request so a slow network can't stall an item save.
    init(
        session: URLSession = .shared,
        userAgent: String = "KeepFresh/1.0 (com.maria.keepfresh)",
        timeout: TimeInterval = 5
    ) {
        self.session = session
        self.userAgent = userAgent
        self.timeout = timeout
    }

    func imageData(forProductNamed name: String) async -> Data? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let searchURL = Self.searchURL(for: trimmed) else { return nil }

        do {
            let (searchData, searchResponse) = try await session.data(for: request(url: searchURL))
            guard Self.isSuccess(searchResponse),
                  let imageURL = Self.firstImageURL(fromSearchJSON: searchData)
            else { return nil }

            let (imageData, imageResponse) = try await session.data(for: request(url: imageURL))
            guard Self.isSuccess(imageResponse), !imageData.isEmpty else { return nil }
            return imageData
        } catch {
            // Network failure, cancellation, or timeout — all non-fatal; the
            // caller just proceeds without a photo.
            return nil
        }
    }

    private func request(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = timeout
        return request
    }

    // MARK: - Pure helpers (network-free, unit-testable)

    /// Open Food Facts search endpoint for a single best match, asking only
    /// for the fields we need. `page_size=1` keeps the payload tiny.
    static func searchURL(for name: String) -> URL? {
        var components = URLComponents(string: "https://world.openfoodfacts.org/cgi/search.pl")
        components?.queryItems = [
            URLQueryItem(name: "search_terms", value: name),
            URLQueryItem(name: "search_simple", value: "1"),
            URLQueryItem(name: "action", value: "process"),
            URLQueryItem(name: "json", value: "1"),
            URLQueryItem(name: "page_size", value: "1"),
            URLQueryItem(name: "fields", value: "product_name,image_front_small_url,image_small_url"),
        ]
        return components?.url
    }

    /// Decodes an Open Food Facts search response and returns the first
    /// product's usable photo URL — preferring the front-of-pack image,
    /// falling back to the generic product image — or nil if the payload is
    /// malformed, empty, or carries no image URL.
    static func firstImageURL(fromSearchJSON data: Data) -> URL? {
        guard let response = try? JSONDecoder().decode(SearchResponse.self, from: data) else { return nil }
        for product in response.products {
            if let urlString = product.imageFrontSmallURL ?? product.imageSmallURL,
               !urlString.isEmpty,
               let url = URL(string: urlString) {
                return url
            }
        }
        return nil
    }

    private static func isSuccess(_ response: URLResponse) -> Bool {
        guard let http = response as? HTTPURLResponse else { return false }
        return (200..<300).contains(http.statusCode)
    }

    /// Minimal mirror of the Open Food Facts search payload — only the fields
    /// requested above, so the decoder stays resilient to the rest of the
    /// (large) response schema changing.
    private struct SearchResponse: Decodable {
        struct Product: Decodable {
            let imageFrontSmallURL: String?
            let imageSmallURL: String?

            enum CodingKeys: String, CodingKey {
                case imageFrontSmallURL = "image_front_small_url"
                case imageSmallURL = "image_small_url"
            }
        }

        let products: [Product]
    }
}
