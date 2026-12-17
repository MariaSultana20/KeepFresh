import Foundation

extension ItemPrefill {
    /// Add Item from a shopping line: its name, category and amount. A line
    /// with no amount starts at 1 in the user's default unit; a line with
    /// no category leaves the picker for the user.
    init(shoppingLine line: ShoppingListItem, defaultUnit: Item.Unit) {
        name = line.name
        category = line.category ?? ""
        quantity = line.quantity ?? 1
        unit = line.unit ?? defaultUnit
        userPhoto = nil
    }
}

/// Steps through the checked shopping lines one Add Item form at a time.
/// Saving a form removes its line from the list; Cancel stops the run and
/// leaves the remaining lines in the cart. UIKit-free; `ShoppingCoordinator`
/// presents the forms.
@MainActor
final class ShoppingRestockFlow {

    private let service: ShoppingListService
    private var pending: [ShoppingListItem]
    private(set) var addedCount = 0
    private(set) var current: ShoppingListItem?

    init(lines: [ShoppingListItem], service: ShoppingListService) {
        self.pending = lines
        self.service = service
    }

    /// The next line to show a form for, or nil when the run is over.
    func next() -> ShoppingListItem? {
        current = pending.isEmpty ? nil : pending.removeFirst()
        return current
    }

    /// The current line's item was saved: take it off the list.
    func didSaveCurrent() async throws {
        guard let line = current else { return }
        addedCount += 1
        try await service.delete([line.id])
    }

    /// Cancel: nothing more is shown.
    func stop() {
        pending.removeAll()
        current = nil
    }

    /// "3 items added to KeepFresh"; nil when nothing was added.
    var summary: String? {
        switch addedCount {
        case 0: nil
        case 1: "1 item added to KeepFresh"
        default: "\(addedCount) items added to KeepFresh"
        }
    }
}
