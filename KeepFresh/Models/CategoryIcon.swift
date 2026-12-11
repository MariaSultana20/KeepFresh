import UIKit

/// The app's preset item categories and the generic picture shown for each
/// — a colorful Microsoft Fluent Emoji 3D icon (MIT-licensed, bundled in
/// `Assets.xcassets/Categories`, fetched by `scripts/fetch-category-icons.sh`).
/// Shown whenever an item has no product-specific image of its own, so every
/// row still reads at a glance ("that's a frozen thing", "that's medicine").
///
/// A pure mapping from a domain value to its UI representation, kept here
/// rather than duplicated at each call site (`ItemRowView`,
/// `ItemDetailsViewController`, the Item Editor's category picker).
///
/// Matching is case/whitespace-insensitive and accepts a few common aliases
/// ("meat", "toiletries", "pets"), so a free-typed category still gets the
/// right icon. Anything unrecognized falls back to the generic package icon
/// rather than showing nothing.
enum CategoryIcon {

    /// Category names offered by the Item Editor's picker, in display order.
    /// Anything else is a user-created category (see `CategoryPickerViewModel`),
    /// shown with the generic "Other" icon unless an alias below matches.
    static let presetCategories = [
        "Dairy", "Bakery", "Meat & Seafood", "Frozen", "Beverages", "Pantry",
        "Snacks", "Baby", "Pet", "Medicine", "Cosmetics", "Personal Care",
        "Household",
    ]

    /// The preset that `text` names or is a known alias of ("meat" →
    /// "Meat & Seafood", "TOILETRIES" → "Personal Care"), or nil when it
    /// matches no preset. Lets the picker suggest the right preset for a
    /// search instead of the user creating a near-duplicate.
    static func presetMatching(_ text: String) -> String? {
        let key = assetKey(for: text)
        guard key != "Other" else { return nil }
        return presetCategories.first { assetKey(for: $0) == key }
    }

    /// Asset catalog name (e.g. "Categories/Frozen") for a category's icon.
    static func assetName(for category: String) -> String {
        "Categories/" + assetKey(for: category)
    }

    /// The category's bundled icon, or a generic SF Symbol if the asset is
    /// somehow missing from the bundle (never expected in a normal build).
    static func image(for category: String) -> UIImage? {
        UIImage(named: assetName(for: category)) ?? UIImage(systemName: "shippingbox.fill")
    }

    private static func assetKey(for category: String) -> String {
        switch normalized(category) {
        case "dairy", "dairy & eggs", "eggs": return "Dairy"
        case "bakery", "bread": return "Bakery"
        case "meat & seafood", "meat and seafood", "meat", "seafood", "fish", "deli": return "MeatSeafood"
        case "frozen", "frozen food", "frozen foods": return "Frozen"
        case "beverages", "beverage", "drinks": return "Beverages"
        case "pantry", "canned", "canned food", "condiments": return "Pantry"
        case "snacks", "snack", "sweets": return "Snacks"
        case "baby", "baby care", "baby food": return "Baby"
        case "pet", "pets", "pet food", "pet care": return "Pet"
        case "medicine", "medicines", "pharmacy", "health": return "Medicine"
        case "cosmetics", "makeup", "beauty", "skincare", "skin care": return "Cosmetics"
        case "personal care", "toiletries", "hygiene": return "PersonalCare"
        case "household", "cleaning": return "Household"
        default: return "Other"
        }
    }

    private static func normalized(_ category: String) -> String {
        category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
