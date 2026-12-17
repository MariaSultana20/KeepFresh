import Foundation

extension Notification.Name {
    /// Posted after any shopping list change, so the Shopping tab's list
    /// and badge stay current when the change came from elsewhere (a toast,
    /// Item Details).
    static let shoppingListDidChange = Notification.Name("KeepFresh.shoppingListDidChange")
}

enum ShoppingListError: LocalizedError, Equatable {
    case emptyName

    var errorDescription: String? {
        switch self {
        case .emptyName: return "Enter a name for the item."
        }
    }
}

/// Every change to the shopping list goes through here, so the
/// "don't add the same thing twice" rule lives in one place. UIKit-free.
@MainActor
final class ShoppingListService {

    enum AddResult: Equatable {
        /// A new line was added.
        case added(ShoppingListItem)
        /// An unchecked line for the same product now has a larger amount.
        case merged(ShoppingListItem)
        /// An unchecked line for the same product already covers it.
        case alreadyOnList(ShoppingListItem)

        var item: ShoppingListItem {
            switch self {
            case .added(let item), .merged(let item), .alreadyOnList(let item): return item
            }
        }
    }

    private let repository: ShoppingListRepository
    private let notificationCenter: NotificationCenter
    private let now: () -> Date

    init(
        repository: ShoppingListRepository,
        notificationCenter: NotificationCenter = .default,
        now: @escaping () -> Date = Date.init
    ) {
        self.repository = repository
        self.notificationCenter = notificationCenter
        self.now = now
    }

    func items() async throws -> [ShoppingListItem] {
        try await repository.allItems()
    }

    /// Adds `name` to the list. When an unchecked line has the same
    /// `ItemNameKey`, its amount grows instead (same unit), or it's left as
    /// it is (no new amount). Different units stay separate lines, because
    /// "1 L" and "2 pcs" of milk can't be added up.
    @discardableResult
    func add(
        name: String, category: String? = nil, quantity: Double? = nil, unit: Item.Unit? = nil
    ) async throws -> AddResult {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ShoppingListError.emptyName }
        // A unit without an amount means nothing on a list line.
        let quantity = quantity.flatMap { $0 > 0 ? $0 : nil }
        let unit = quantity == nil ? nil : unit

        let key = ItemNameKey.key(for: trimmed)
        let existing = try await repository.allItems()
            .filter { !$0.isChecked && $0.nameKey == key }
            .sorted { $0.createdAt < $1.createdAt }

        guard let quantity else {
            if let match = existing.first { return .alreadyOnList(match) }
            return try await insert(ShoppingListItem(name: trimmed, category: category, createdAt: now()))
        }
        if var match = existing.first(where: { $0.quantity != nil && $0.unit == unit }) {
            match.quantity = (match.quantity ?? 0) + quantity
            if match.category == nil { match.category = category }
            try await save(match)
            return .merged(match)
        }
        if var match = existing.first(where: { $0.quantity == nil }) {
            match.quantity = quantity
            match.unit = unit
            if match.category == nil { match.category = category }
            try await save(match)
            return .merged(match)
        }
        return try await insert(ShoppingListItem(
            name: trimmed, category: category, quantity: quantity, unit: unit, createdAt: now()
        ))
    }

    /// Adds what's left of a used-up or wanted `item`, with its usual amount.
    @discardableResult
    func add(_ item: Item) async throws -> AddResult {
        try await add(name: item.name, category: item.category, quantity: item.quantity, unit: item.unit)
    }

    func setChecked(_ checked: Bool, for item: ShoppingListItem) async throws {
        var updated = item
        updated.isChecked = checked
        updated.checkedAt = checked ? now() : nil
        try await save(updated)
    }

    /// Saves an edited line (name, amount). The name key follows the name.
    func update(_ item: ShoppingListItem) async throws {
        let trimmed = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ShoppingListError.emptyName }
        var updated = item
        updated.name = trimmed
        updated.nameKey = ItemNameKey.key(for: trimmed)
        if updated.quantity.map({ $0 <= 0 }) ?? true {
            updated.quantity = nil
            updated.unit = nil
        }
        try await save(updated)
    }

    func delete(_ ids: [UUID]) async throws {
        try await repository.delete(ids: ids)
        didChange()
    }

    func clearChecked() async throws {
        let checked = try await repository.allItems().filter(\.isChecked).map(\.id)
        try await delete(checked)
    }

    func deleteAll() async throws {
        try await repository.deleteAll()
        didChange()
    }

    private func insert(_ item: ShoppingListItem) async throws -> AddResult {
        try await save(item)
        return .added(item)
    }

    private func save(_ item: ShoppingListItem) async throws {
        try await repository.save(item)
        didChange()
    }

    private func didChange() {
        notificationCenter.post(name: .shoppingListDidChange, object: self)
    }
}
