import Foundation

/// The bundled list of common expiring products (generated from
/// `data/item-catalog.json` by `scripts/fetch-item-images.py`) and the rules
/// for matching what a user typed to one of them, so "Organic whole milk
/// 1L" or "hot dogs" resolve to a generic picture of milk or sausages.
///
/// Pure value type with no UIKit or bundle access: the caller supplies the
/// entries (see `BundledProductImageService` for loading the real ones), so
/// matching is unit-testable with a handful of fixtures.
struct ProductCatalog {

    struct Entry: Decodable, Equatable {
        let id: String
        let name: String
        let category: String
        let synonyms: [String]
        /// Asset catalog name of the product image (e.g. "Items/milk"), or nil
        /// when none was found; the app then shows the category icon.
        let image: String?
        /// Typical days it stays good once opened, or nil when the catalog
        /// has no figure (non-food, or shelf-stable after opening).
        var openedDays: Int? = nil
    }

    let entries: [Entry]
    private let index: [String: Entry]

    init(entries: [Entry]) {
        self.entries = entries
        var index: [String: Entry] = [:]
        // Exact names and synonyms first, so a singular/plural spelling of
        // one item can never shadow another item's exact name.
        for entry in entries {
            for term in [entry.name] + entry.synonyms {
                let key = Self.normalizedWords(term).joined(separator: " ")
                if !key.isEmpty, index[key] == nil { index[key] = entry }
            }
        }
        for entry in entries {
            for term in [entry.name] + entry.synonyms {
                for key in Self.numberVariants(of: Self.normalizedWords(term)) where index[key] == nil {
                    index[key] = entry
                }
            }
        }
        self.index = index
    }

    /// Decodes the `{"items": [...]}` JSON the asset script writes.
    init(jsonData: Data) throws {
        struct File: Decodable { let items: [Entry] }
        self.init(entries: try JSONDecoder().decode(File.self, from: jsonData).items)
    }

    /// Best catalog entry for free text, or nil. The whole text is tried
    /// first, then ever-shorter runs of its words, longest first, so
    /// "chocolate milk" beats "milk" and "organic whole milk 1l" finds
    /// "whole milk". Among runs of equal length the rightmost wins, since in
    /// English the product noun usually comes last ("strawberry jam").
    func match(_ text: String) -> Entry? {
        detailedMatch(text)?.entry
    }

    /// A catalog entry found in some text, and the text's other words.
    struct Match: Equatable {
        let entry: Entry
        /// The normalized words of the text outside the matched name:
        /// empty when the text is just the name ("Semi Skimmed Milk"),
        /// ["de", "soja"] for "Salsa de Soja".
        let otherWords: [String]
    }

    /// `match`, plus what else the text says besides the matched name.
    func detailedMatch(_ text: String) -> Match? {
        let words = Self.normalizedWords(text)
        guard !words.isEmpty else { return nil }
        for length in stride(from: words.count, through: 1, by: -1) {
            for start in stride(from: words.count - length, through: 0, by: -1) {
                if let entry = index[words[start..<start + length].joined(separator: " ")] {
                    return Match(entry: entry, otherWords: Array(words[..<start] + words[(start + length)...]))
                }
            }
        }
        return nil
    }

    // MARK: - Normalization

    /// Lower-cased words with punctuation removed and sizes/quantities
    /// ("500g", "1l", "2x") dropped, since those never name the product.
    static func normalizedWords(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && $0.rangeOfCharacter(from: .decimalDigits) == nil }
    }

    /// Naive singular/plural spellings of a phrase, varying its last word
    /// ("hot dog" ⇄ "hot dogs", "candies" → "candy").
    private static func numberVariants(of words: [String]) -> [String] {
        guard let last = words.last else { return [] }
        let head = words.dropLast().joined(separator: " ")
        var forms: [String] = []
        if last.hasSuffix("ies") { forms.append(String(last.dropLast(3)) + "y") }
        if last.hasSuffix("es") { forms.append(String(last.dropLast(2))) }
        if last.hasSuffix("s") {
            forms.append(String(last.dropLast()))
        } else {
            forms.append(last + "s")
            forms.append(last + "es")
            if last.hasSuffix("y") { forms.append(String(last.dropLast()) + "ies") }
        }
        return forms.map { head.isEmpty ? $0 : head + " " + $0 }
    }
}
