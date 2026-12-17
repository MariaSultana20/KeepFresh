import Foundation

/// One item leaving stock: used up or thrown away. These records are the
/// history the stats are built from, so they outlive the item itself.
/// Deleting an item (a mistake) records nothing.
struct ItemEvent: Identifiable, Codable, Equatable {

    enum Kind: String, Codable, CaseIterable {
        case used
        case discarded
    }

    var id: UUID
    var itemID: UUID
    var itemName: String
    var category: String
    /// The amount that left stock, in `unit`. Can be less than the item's
    /// full quantity when only part of it was used.
    var quantity: Double
    var unit: Item.Unit
    var kind: Kind
    var date: Date
    var statusAtEvent: ExpiryStatus
    /// Days from the event to the expiry date; negative means it happened
    /// after the item expired.
    var daysFromExpiry: Int

    init(
        id: UUID = UUID(),
        itemID: UUID,
        itemName: String,
        category: String,
        quantity: Double,
        unit: Item.Unit,
        kind: Kind,
        date: Date,
        statusAtEvent: ExpiryStatus,
        daysFromExpiry: Int
    ) {
        self.id = id
        self.itemID = itemID
        self.itemName = itemName
        self.category = category
        self.quantity = quantity
        self.unit = unit
        self.kind = kind
        self.date = date
        self.statusAtEvent = statusAtEvent
        self.daysFromExpiry = daysFromExpiry
    }

    /// Builds the event for `amount` of `item` leaving stock at `date`. The
    /// status and day count come from `ExpiryStatusCalculator`, so history
    /// always agrees with what the item showed at that moment.
    init(
        item: Item,
        amount: Double,
        kind: Kind,
        date: Date,
        policy: ExpiryPolicy = .default,
        calendar: Calendar = .current,
        timeZone: TimeZone = .current
    ) {
        self.init(
            itemID: item.id,
            itemName: item.name,
            category: item.category,
            quantity: amount,
            unit: item.unit,
            kind: kind,
            date: date,
            statusAtEvent: ExpiryStatusCalculator.status(
                for: item.effectiveExpiryDate(calendar: calendar), referenceDate: date, policy: policy, calendar: calendar, timeZone: timeZone
            ),
            daysFromExpiry: ExpiryStatusCalculator.daysUntilExpiry(
                from: item.effectiveExpiryDate(calendar: calendar), referenceDate: date, calendar: calendar, timeZone: timeZone
            )
        )
    }
}
