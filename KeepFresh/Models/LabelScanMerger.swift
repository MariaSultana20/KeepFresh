import Foundation

/// What the language model suggested for a label: a product name and one
/// of the preset categories. It's never asked about dates or sizes.
struct LabelNameSuggestion: Equatable, Sendable {
    var name: String?
    var category: String?
}

/// Combines the rules reading with the model's suggestion. Pure.
///
/// - Date and size always come from the rules: they're checkable patterns,
///   and a model that guesses a plausible date would be worse than none.
/// - Name and category come from the model when it gave a usable name,
///   otherwise from the rules. Its category counts only with a name. A
///   catalog match that is a whole big line (`.catalog`) is kept: it's a
///   known product, the model a reading. One word of a longer or smaller
///   line (`.catalogWord`) isn't: "Salsa" in "Salsa de Soja" is soy sauce.
enum LabelScanMerger {

    static let maximumNameLength = 40

    static func merge(rules: LabelScanResult, suggestion: LabelNameSuggestion?) -> LabelScanResult {
        guard let suggestion else { return rules }
        // A category without a name is the model guessing at a label
        // that didn't say what the product is (the back of a pack, say).
        guard let name = usableName(suggestion.name) else { return rules }
        if let source = rules.nameSource, source >= .catalog { return rules }
        var merged = rules
        merged.name = name
        merged.nameSource = .model
        if let category = presetCategory(suggestion.category) {
            merged.category = category
        } else if rules.nameSource == .catalogWord {
            // That category belonged to the catalog product just overruled.
            merged.category = nil
        }
        return merged
    }

    static func usableName(_ name: String?) -> String? {
        guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.count <= maximumNameLength,
              trimmed.contains(where: \.isLetter) else { return nil }
        return trimmed
    }

    /// The preset spelled as the app spells it, or nil if it isn't one.
    static func presetCategory(_ category: String?) -> String? {
        guard let category = category?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return CategoryIcon.presetCategories.first {
            $0.compare(category, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
    }
}
