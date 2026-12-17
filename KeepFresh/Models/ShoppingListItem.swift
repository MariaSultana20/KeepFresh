import Foundation

/// One line on the shopping list: something to buy, not something in stock.
/// Quantity and unit are optional ("Bread" is enough); when both are set,
/// adding the same product again raises the amount instead of adding a row.
struct ShoppingListItem: Identifiable, Equatable, Codable {
    var id: UUID
    var name: String
    /// `ItemNameKey` of `name`, stored so duplicates match without
    /// re-normalising every row.
    var nameKey: String
    var category: String?
    var quantity: Double?
    var unit: Item.Unit?
    var isChecked: Bool
    var createdAt: Date
    var checkedAt: Date?

    init(
        id: UUID = UUID(),
        name: String,
        category: String? = nil,
        quantity: Double? = nil,
        unit: Item.Unit? = nil,
        isChecked: Bool = false,
        createdAt: Date = Date(),
        checkedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.nameKey = ItemNameKey.key(for: name)
        self.category = category
        self.quantity = quantity
        self.unit = unit
        self.isChecked = isChecked
        self.createdAt = createdAt
        self.checkedAt = checkedAt
    }

    /// "2 L", "3 pcs"; nil when there's no amount. A quantity without a
    /// unit reads as a plain count ("2").
    var amountText: String? {
        guard let quantity else { return nil }
        guard let unit else { return Item.formatQuantity(quantity) }
        return "\(Item.formatQuantity(quantity)) \(unit.displayName)"
    }
}
