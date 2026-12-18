import Foundation

/// Wording for an item row's second line. Pure (takes the reference date
/// and calendar), so it's unit tested.
///
/// The expiry comes first: on a narrow screen the end of the line is what
/// gets cut off, and the expiry is the part people scan the list for. The
/// category isn't shown (the photo or category icon already shows it);
/// the row's VoiceOver label still says it.
enum ItemRowText {

    /// "Expires in 2 days · Opened · 1 pc". The expiry leads even for an
    /// opened item: next to the status badge a Home row has room for only
    /// about 20 characters, and "Opened · " alone would use half of them.
    static func subtitle(for item: Item, referenceDate: Date = Date(), calendar: Calendar = .current) -> String {
        let expiry = ExpiryStatusCalculator.displayText(
            for: item.effectiveExpiryDate(calendar: calendar), referenceDate: referenceDate,
            calendar: calendar, timeZone: calendar.timeZone
        )
        var parts = [expiry]
        if item.isOpened { parts.append("Opened") }
        parts.append(quantity(item.quantity, unit: item.unit))
        return parts.joined(separator: " · ")
    }

    /// "1 pc", "2 pcs", "500 g". Only pieces have a singular; the other
    /// units are symbols ("1 L") or read fine either way ("1 pack").
    static func quantity(_ value: Double, unit: Item.Unit) -> String {
        let unitText = unit == .piece && value == 1 ? "pc" : unit.displayName
        return "\(Item.formatQuantity(value)) \(unitText)"
    }
}
