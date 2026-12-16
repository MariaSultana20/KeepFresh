import Foundation

/// Logic for the "How many did you use?" sheet. Count units (pcs, pack,
/// box) use a stepper; weights and volumes use a number field with
/// quarter/half/all shortcuts.
@MainActor
final class ConsumptionAmountViewModel {

    enum Input {
        case stepper
        case number
    }

    struct Shortcut: Equatable {
        let title: String
        let accessibilityLabel: String
        let amount: Double
    }

    let item: Item
    let kind: ItemEvent.Kind
    /// Adds the expiry date to the sheet, for callers where the user picked
    /// a product rather than this exact batch.
    private let showsExpiry: Bool
    private let locale: Locale

    /// The amount currently chosen. Starts at one unit (or all of it, if
    /// there's less than one).
    private(set) var amount: Double
    /// Raw text from the number field, kept so validation can tell an empty
    /// field from a zero.
    private(set) var amountText: String

    init(item: Item, kind: ItemEvent.Kind, showsExpiry: Bool = false, locale: Locale = .current) {
        self.item = item
        self.kind = kind
        self.showsExpiry = showsExpiry
        self.locale = locale
        let start = min(1, item.quantity)
        amount = start
        amountText = Self.format(start, locale: locale)
    }

    /// Whether `item` should ask for an amount at all. A single counted
    /// thing is used whole; anything else might be used in part.
    static func needsAmount(for item: Item) -> Bool {
        !(isCountUnit(item.unit) && item.quantity <= 1)
    }

    static func isCountUnit(_ unit: Item.Unit) -> Bool {
        switch unit {
        case .piece, .pack, .box: return true
        case .gram, .kilogram, .milliliter, .liter: return false
        }
    }

    var input: Input { Self.isCountUnit(item.unit) ? .stepper : .number }

    var title: String {
        switch (input, kind) {
        case (.stepper, .used): return "How many did you use?"
        case (.stepper, .discarded): return "How many did you throw away?"
        case (.number, .used): return "How much did you use?"
        case (.number, .discarded): return "How much did you throw away?"
        }
    }

    /// "Done" rather than "Mark Used": a longer button truncates the title.
    var doneTitle: String { "Done" }

    /// "of 6 pcs"
    var totalText: String { "of \(Item.formatQuantity(item.quantity)) \(item.unit.displayName)" }

    /// The line above the input: "of 2 L", or "of 2 L · Expires in 3 days"
    /// when the batch needs naming.
    var detailText: String {
        guard showsExpiry else { return totalText }
        return "\(totalText) · \(ExpiryStatusCalculator.displayText(for: item.effectiveExpiryDate))"
    }

    /// "2 pcs", for the stepper's value label.
    var amountDisplayText: String { "\(Item.formatQuantity(amount)) \(item.unit.displayName)" }

    var stepperMinimum: Double { min(1, item.quantity) }
    var stepperMaximum: Double { item.quantity }

    var shortcuts: [Shortcut] {
        switch input {
        case .stepper:
            return [Shortcut(title: "All", accessibilityLabel: "All \(totalText.dropFirst(3))", amount: item.quantity)]
        case .number:
            return [
                Shortcut(title: "¼", accessibilityLabel: "A quarter", amount: item.quantity / 4),
                Shortcut(title: "½", accessibilityLabel: "Half", amount: item.quantity / 2),
                Shortcut(title: "All", accessibilityLabel: "All", amount: item.quantity),
            ]
        }
    }

    /// The amount to use, or nil while the input isn't valid.
    var validAmount: Double? {
        guard amount > 0, amount <= item.quantity + ItemConsumptionService.wholeAmountTolerance else { return nil }
        return min(amount, item.quantity)
    }

    /// Shown under the field while the input isn't valid.
    var validationMessage: String? {
        guard validAmount == nil else { return nil }
        if amountText.trimmingCharacters(in: .whitespaces).isEmpty { return "Enter an amount." }
        if amount <= 0 { return "Enter an amount greater than zero." }
        return "You have \(Item.formatQuantity(item.quantity)) \(item.unit.displayName)."
    }

    var isAll: Bool {
        guard let validAmount else { return false }
        return ItemConsumptionService.isWholeAmount(validAmount, of: item)
    }

    func setStepperValue(_ value: Double) {
        amount = min(max(value, stepperMinimum), stepperMaximum)
        amountText = Self.format(amount, locale: locale)
    }

    func setAmountText(_ text: String) {
        amountText = text
        amount = Self.parse(text, locale: locale) ?? 0
    }

    func select(_ shortcut: Shortcut) {
        amount = shortcut.amount
        amountText = Self.format(amount, locale: locale)
    }

    static func parse(_ text: String, locale: Locale) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        return formatter.number(from: trimmed)?.doubleValue
    }

    static func format(_ value: Double, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 3
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}
