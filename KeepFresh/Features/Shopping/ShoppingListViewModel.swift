import Foundation

/// Presentation state for the Shopping tab: the To Buy and In Cart
/// sections, the share text and the tab badge count. UIKit-free; the view
/// controller renders it and forwards taps.
@MainActor
final class ShoppingListViewModel {

    enum SectionID: Hashable {
        case toBuy, inCart
    }

    struct Section: Equatable {
        let id: SectionID
        let title: String
        let items: [ShoppingListItem]
    }

    private let service: ShoppingListService
    private(set) var items: [ShoppingListItem] = []
    private(set) var hasLoaded = false

    init(service: ShoppingListService) {
        self.service = service
    }

    let title = "Shopping"
    let emptyStateTitle = "Your list is empty"
    let emptyStateMessage = "Add what you need to buy. Items you use up can be added here too."

    func load() async throws {
        items = try await service.items()
        hasLoaded = true
    }

    /// Oldest first, so the list reads in the order things were added.
    var toBuy: [ShoppingListItem] {
        items.filter { !$0.isChecked }.sorted { ($0.createdAt, $0.name) < ($1.createdAt, $1.name) }
    }

    /// Most recently checked first: what just went in the cart is on top.
    var inCart: [ShoppingListItem] {
        items.filter(\.isChecked).sorted {
            ($0.checkedAt ?? .distantPast, $1.name) > ($1.checkedAt ?? .distantPast, $0.name)
        }
    }

    /// Empty sections are left out.
    var sections: [Section] {
        [
            Section(id: .toBuy, title: "To Buy", items: toBuy),
            Section(id: .inCart, title: "In Cart", items: inCart),
        ].filter { !$0.items.isEmpty }
    }

    var isEmpty: Bool { items.isEmpty }
    var hasChecked: Bool { items.contains(where: \.isChecked) }
    var uncheckedCount: Int { items.filter { !$0.isChecked }.count }

    /// Tab badge: the unchecked count, or nil to hide it.
    var badgeValue: String? {
        uncheckedCount == 0 ? nil : "\(uncheckedCount)"
    }

    func item(id: UUID) -> ShoppingListItem? {
        items.first { $0.id == id }
    }

    /// "• Milk (2 L)" per line, To Buy first; nil when the list is empty.
    var shareText: String? {
        let lines = (toBuy + inCart).map { item in
            item.amountText.map { "• \(item.name) (\($0))" } ?? "• \(item.name)"
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// "Milk, 2 L, in cart" for VoiceOver.
    func accessibilityLabel(for item: ShoppingListItem) -> String {
        [item.name, item.amountText, item.isChecked ? "in cart" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    /// The amount typed in the edit sheet. Empty text is "no amount"
    /// (`value` nil); text that isn't a positive number returns nil.
    struct ParsedQuantity: Equatable { let value: Double? }

    static func parseQuantity(_ text: String, locale: Locale = .current) -> ParsedQuantity? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ParsedQuantity(value: nil) }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        let number = formatter.number(from: trimmed)?.doubleValue
            ?? Double(trimmed.replacingOccurrences(of: ",", with: "."))
        guard let number, number.isFinite, number > 0 else { return nil }
        return ParsedQuantity(value: number)
    }

    // MARK: Changes

    /// Quick add. Returns a short confirmation when the text matched a line
    /// already on the list, so the screen can say why nothing new appeared.
    @discardableResult
    func add(text: String) async throws -> String? {
        let result = try await service.add(name: text)
        try await load()
        if case .alreadyOnList(let item) = result { return "\(item.name) is already on your list" }
        return nil
    }

    func toggle(id: UUID) async throws {
        guard let item = item(id: id) else { return }
        try await service.setChecked(!item.isChecked, for: item)
        try await load()
    }

    func update(_ item: ShoppingListItem) async throws {
        try await service.update(item)
        try await load()
    }

    func delete(id: UUID) async throws {
        try await service.delete([id])
        try await load()
    }

    func clearChecked() async throws {
        try await service.clearChecked()
        try await load()
    }

    func deleteAll() async throws {
        try await service.deleteAll()
        try await load()
    }
}
