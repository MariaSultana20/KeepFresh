import Foundation

/// Data and search rules for the Item Editor's category picker. UIKit-free
/// so the matching rules are unit-tested.
///
/// The picker offers the presets plus the user's own categories, read back
/// from saved items: a custom category exists as long as some item uses
/// it, so there's no separate category store to keep in sync. When a
/// search matches no existing name, the picker offers to create it.
@MainActor
final class CategoryPickerViewModel {

    /// What the list shows for one search query.
    struct Results: Equatable {
        /// The trimmed query, offered as a new category ("Add "Spices"").
        /// Nil when the query is empty, already names a category, or is an
        /// alias of a preset.
        var createOption: String?
        /// Presets whose name contains the query, or that the query is an
        /// alias of ("drinks" → Beverages).
        var suggested: [String]
        /// The user's own categories whose name contains the query.
        var custom: [String]
    }

    /// The category the editor currently has (may be empty).
    let selectedCategory: String
    private let itemRepository: ItemRepository
    private(set) var customCategories: [String] = []

    init(itemRepository: ItemRepository, selectedCategory: String) {
        self.itemRepository = itemRepository
        self.selectedCategory = selectedCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        customCategories = Self.customCategories(from: [self.selectedCategory])
    }

    /// Reads the user's custom categories from their saved items.
    func load() async throws {
        let items = try await itemRepository.fetchAll()
        customCategories = Self.customCategories(from: items.map(\.category) + [selectedCategory])
    }

    func results(for query: String) -> Results {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return Results(createOption: nil, suggested: CategoryIcon.presetCategories, custom: customCategories)
        }

        let aliasMatch = CategoryIcon.presetMatching(trimmed)
        let suggested = CategoryIcon.presetCategories.filter {
            $0.localizedCaseInsensitiveContains(trimmed) || $0 == aliasMatch
        }
        let custom = customCategories.filter { $0.localizedCaseInsensitiveContains(trimmed) }
        // A known alias ("drinks") points at its preset rather than
        // offering a near-duplicate category.
        let alreadyExists = aliasMatch != nil || customCategories.contains {
            $0.caseInsensitiveCompare(trimmed) == .orderedSame
        }
        return Results(createOption: alreadyExists ? nil : trimmed, suggested: suggested, custom: custom)
    }

    func isSelected(_ category: String) -> Bool {
        category.caseInsensitiveCompare(selectedCategory) == .orderedSame
    }

    /// Non-preset names, trimmed, de-duplicated ignoring case (first
    /// spelling wins) and sorted the way Finder sorts names.
    private static func customCategories(from names: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for name in names {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  !CategoryIcon.presetCategories.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }),
                  seen.insert(trimmed.lowercased()).inserted
            else { continue }
            result.append(trimmed)
        }
        return result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
