import Foundation

/// How many days an item is likely to stay good once opened — the value
/// the Mark as Opened sheet and the Add form start from.
///
/// Order: what the user chose last time for the same product (by
/// `ItemNameKey`), then the catalog's figure for the matched product, then
/// a default for the item's category. Pure, so it's tested without UIKit.
struct OpenedShelfLife {
    /// Range the steppers allow.
    static let range = 1...365

    /// `days` pulled into `range`.
    static func clamped(_ days: Int) -> Int {
        min(max(days, range.lowerBound), range.upperBound)
    }
    /// Used when neither the user, the catalog nor the category has a figure.
    static let fallbackDays = 7

    private let rememberedDays: [String: Int]
    private let catalog: ProductCatalog

    init(rememberedDays: [String: Int], catalog: ProductCatalog) {
        self.rememberedDays = rememberedDays
        self.catalog = catalog
    }

    func suggestedDays(forName name: String, category: String) -> Int {
        let days = rememberedDays[ItemNameKey.key(for: name)]
            ?? catalog.match(name)?.openedDays
            ?? Self.categoryDefault(for: category)
        return Self.clamped(days)
    }

    func suggestedDays(for item: Item) -> Int {
        suggestedDays(forName: item.name, category: item.category)
    }

    /// Conservative defaults per category for products the catalog
    /// doesn't know.
    static func categoryDefault(for category: String) -> Int {
        switch category {
        case "Dairy": return 5
        case "Bakery": return 5
        case "Beverages": return 7
        case "Meat & Seafood": return 2
        case "Pantry": return 30
        case "Baby": return 2
        case "Pet": return 3
        default: return fallbackDays
        }
    }
}
