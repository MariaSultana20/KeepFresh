import Combine
import Foundation

/// Per-field validation result for the Item Editor form. Same shape/spirit
/// as `EmailFormValidation` on the auth screens — field-specific errors
/// shown inline under each field rather than one shared banner.
struct ItemFormValidation {
    var nameError: String?
    var categoryError: String?
    var quantityError: String?
    var expiryDateError: String?

    var isValid: Bool {
        nameError == nil && categoryError == nil && quantityError == nil && expiryDateError == nil
    }
}

/// Owns validation and persistence for the Item Editor. One shared view
/// model for both Add and Edit, per the Build Plan's "one shared view in
/// two modes" spec — pass `existingItem` for Edit, leave it nil for Add.
///
/// Deliberately UIKit-free, like `AuthViewModel` — no alerts, no haptics —
/// so it stays testable and the view controller only translates its
/// published state into UI.
@MainActor
final class ItemEditorViewModel {

    /// Nil for Add mode. For Edit mode, only this item's `id`, `createdAt`,
    /// and `notificationIdentifiers` survive into the saved record — every
    /// other field is replaced by whatever the form currently holds.
    private let existingItem: Item?
    private let itemRepository: ItemRepository
    private let notificationService: NotificationServiceProtocol
    private let productImageService: ProductImageServiceProtocol

    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    /// Set by the coordinator; called once `save` succeeds.
    var onSaved: ((Item) -> Void)?
    /// Set by the coordinator; called when the user taps Cancel. Routing
    /// cancellation through here (rather than the view controller calling
    /// `dismiss` on itself directly) keeps the coordinator as the single
    /// place that owns presenting *and* dismissing this modal, matching
    /// `AddItemCoordinator`'s own doc comment.
    var onCancel: (() -> Void)?
    /// Set by the coordinator to push the category picker. Passes the
    /// current category and whether to focus the picker's search field
    /// (true when reached with Return from Item Name, so typing continues).
    var onChooseCategory: ((_ current: String, _ focusSearch: Bool) -> Void)?

    var isEditing: Bool { existingItem != nil }
    var navigationTitle: String { isEditing ? "Edit Item" : "Add Item" }
    var saveButtonTitle: String { isEditing ? "Save Changes" : "Add Item" }
    /// Add mode starts with the cursor in Name so the user can type
    /// straight away. Edit mode doesn't: the user often only wants to
    /// change a date, and a keyboard would cover half the form.
    var shouldAutoFocusName: Bool { !isEditing }

    /// Initial field values to populate the form with — the existing item's
    /// values in Edit mode, sensible defaults in Add mode (today's date,
    /// 1 piece, the spec's default 7-day reminder).
    var initialName: String { existingItem?.name ?? "" }
    var initialCategory: String { existingItem?.category ?? "" }
    var initialQuantity: Double { existingItem?.quantity ?? 1 }
    var initialUnit: Item.Unit { existingItem?.unit ?? .piece }
    var initialPurchaseDate: Date { existingItem?.purchaseDate ?? Date() }
    var initialExpiryDate: Date { existingItem?.expiryDate ?? Date() }
    var initialNote: String { existingItem?.note ?? "" }
    var initialReminderDaysBefore: Int { existingItem?.reminderDaysBefore ?? 7 }

    /// New items can't be backdated into the past — existing (possibly
    /// already-expired) records keep whatever date they have and can be
    /// edited freely, per the spec: "New records cannot select past dates;
    /// existing expired records remain editable."
    var minimumExpiryDate: Date? {
        isEditing ? nil : Calendar.current.startOfDay(for: Date())
    }

    init(
        itemRepository: ItemRepository,
        notificationService: NotificationServiceProtocol,
        productImageService: ProductImageServiceProtocol,
        existingItem: Item? = nil
    ) {
        self.itemRepository = itemRepository
        self.notificationService = notificationService
        self.productImageService = productImageService
        self.existingItem = existingItem
    }

    /// Largest reminder lead time (in whole days) that still fires on or
    /// after the purchase date — i.e. the day gap between purchase and
    /// expiry. A longer lead time would schedule the reminder before the
    /// item was even bought, which is meaningless. Returns 0 when expiry is
    /// on/before the purchase date.
    func maxReminderDaysBefore(purchaseDate: Date, expiryDate: Date, calendar: Calendar = .current) -> Int {
        let startPurchase = calendar.startOfDay(for: purchaseDate)
        let startExpiry = calendar.startOfDay(for: expiryDate)
        let days = calendar.dateComponents([.day], from: startPurchase, to: startExpiry).day ?? 0
        return max(0, days)
    }

    /// Whether a reminder set `daysBefore` days before expiry still fires on
    /// or after the purchase date. Thin wrapper over `maxReminderDaysBefore`
    /// so the view and tests share one source of truth for the rule.
    func isReminderValid(daysBefore: Int, purchaseDate: Date, expiryDate: Date, calendar: Calendar = .current) -> Bool {
        daysBefore <= maxReminderDaysBefore(purchaseDate: purchaseDate, expiryDate: expiryDate, calendar: calendar)
    }

    /// Quantity range the stepper moves within. Typing can still enter a
    /// fraction (0.5 kg); the stepper just never steps below 1.
    static let quantityStepperRange: ClosedRange<Double> = 1...999

    /// The quantity after one stepper tap: `direction` > 0 adds 1, < 0
    /// subtracts 1. Keeps any fraction (2.5 → 3.5), clamps to
    /// `quantityStepperRange`, and treats empty/invalid text as 1 so the
    /// first tap always lands on a sensible number.
    func steppedQuantity(fromText text: String, direction: Int) -> Double {
        let range = Self.quantityStepperRange
        guard let current = Double(text.trimmingCharacters(in: .whitespaces)), current > 0 else {
            return range.lowerBound
        }
        let step: Double = direction > 0 ? 1 : (direction < 0 ? -1 : 0)
        return min(range.upperBound, max(range.lowerBound, current + step))
    }

    func validate(name: String, category: String, quantityText: String, expiryDate: Date?) -> ItemFormValidation {
        var result = ItemFormValidation()

        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.nameError = "Enter a name."
        }
        if category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.categoryError = "Choose or enter a category."
        }
        if let quantity = Double(quantityText), quantity > 0 {
            // valid
        } else {
            result.quantityError = "Enter a quantity greater than 0."
        }
        if expiryDate == nil {
            result.expiryDateError = "Choose an expiry date."
        }

        return result
    }

    /// Builds the record from the form's current values and persists it.
    /// Callers are expected to have already validated the form — this
    /// doesn't re-validate, it trusts its inputs and just saves them.
    func save(
        name: String,
        category: String,
        quantity: Double,
        unit: Item.Unit,
        purchaseDate: Date,
        expiryDate: Date,
        note: String,
        reminderDaysBefore: Int
    ) {
        errorMessage = nil
        isLoading = true

        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var item = Item(
            id: existingItem?.id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category.trimmingCharacters(in: .whitespacesAndNewlines),
            quantity: quantity,
            unit: unit,
            purchaseDate: purchaseDate,
            expiryDate: expiryDate,
            note: trimmedNote.isEmpty ? nil : trimmedNote,
            reminderDaysBefore: reminderDaysBefore,
            // Starting point for notificationService.reschedule(for:) below —
            // it reads this as "what to cancel first," then the return
            // value (fresh identifiers, or none if the reminder would
            // already be in the past) replaces it before the single save.
            notificationIdentifiers: existingItem?.notificationIdentifiers ?? [],
            // Start from any photo the item already had (edit mode); the
            // best-effort fetch below only replaces it on a successful hit,
            // so a later miss or offline save never wipes an existing photo.
            imageData: existingItem?.imageData,
            hasUserPhoto: existingItem?.hasUserPhoto ?? false,
            createdAt: existingItem?.createdAt ?? Date(),
            updatedAt: Date()
        )

        Task {
            defer { isLoading = false }
            // Generic picture of the product, matched by name. A miss keeps
            // the item's existing picture, unless the item was renamed: that
            // picture showed the old product, so drop it and let the UI fall
            // back to the category icon. Never an error.
            // The user's own photo always wins: never look up or replace it.
            if item.hasUserPhoto {
                // Keep it as is.
            } else if let fetchedImageData = await productImageService.imageData(forProductNamed: item.name) {
                item.imageData = fetchedImageData
            } else if let existingItem, existingItem.name.caseInsensitiveCompare(item.name) != .orderedSame {
                item.imageData = nil
            }
            item.notificationIdentifiers = await notificationService.reschedule(for: item)
            do {
                try await itemRepository.save(item)
                onSaved?(item)
            } catch {
                // ItemRepository's errors are whatever SwiftData/the fetch
                // layer throws (there's no ItemRepositoryError case today,
                // unlike AuthError) — surface localizedDescription rather
                // than silently failing, and leave a note for a future pass
                // to give this a friendlier, typed error surface.
                errorMessage = "Couldn't save this item: \(error.localizedDescription)"
            }
        }
    }
}
