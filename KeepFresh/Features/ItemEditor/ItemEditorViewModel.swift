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
/// Deliberately UIKit-free — no alerts, no haptics —
/// so it stays testable and the view controller only translates its
/// published state into UI.
/// Where the user wants to get their own item photo from.
enum ItemPhotoSource: Equatable {
    case camera
    case library
}

/// Starting values for Add mode when the user is re-buying something they
/// know: Buy Again on Item Details (and later the shopping list). Never
/// carries an expiry date: a new purchase has its own, and a copied one
/// would silently be wrong.
struct ItemPrefill: Equatable {
    var name: String
    var category: String
    var unit: Item.Unit
    var quantity: Double
    /// The user's own photo, if the source item had one. The automatic
    /// catalog picture isn't copied: Save looks it up again from the name.
    var userPhoto: Data?

    /// Buy Again from `item`: same product, same usual amount.
    init(buyingAgain item: Item) {
        name = item.name
        category = item.category
        unit = item.unit
        quantity = item.quantity
        userPhoto = item.hasUserPhoto ? item.imageData : nil
    }
}

/// What Save should do with a new item. Add mode asks before creating a
/// second batch that's indistinguishable from one the user already has.
enum ItemSaveDecision: Equatable {
    case save
    /// `existing` has the same name key, expiry day and unit: offer to add
    /// the new quantity to it instead.
    case askMerge(existing: Item)
}

@MainActor
final class ItemEditorViewModel {

    /// Nil for Add mode. For Edit mode, only this item's `id` and
    /// `createdAt` survive into the saved record — every
    /// other field is replaced by whatever the form currently holds.
    private let existingItem: Item?
    /// Add mode's starting values in place of the blank defaults.
    private let prefill: ItemPrefill?
    private let itemRepository: ItemRepository
    private let productImageService: ProductImageServiceProtocol
    /// Supplies Add mode's defaults (unit, reminder); Edit keeps the item's.
    private let settings: AppSettings
    private let catalog: () -> ProductCatalog
    /// Suggestions for the "Already opened?" days; built on first use so
    /// the catalog only loads if the user turns the switch on.
    private lazy var openedShelfLife = OpenedShelfLife(
        rememberedDays: settings.openedDaysByNameKey, catalog: catalog()
    )

    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    /// The user's own photo the form will save, or nil to use the automatic
    /// catalog picture. Starts as the item's photo in Edit mode only when
    /// that photo is the user's own (`Item.hasUserPhoto`).
    @Published private(set) var userPhotoData: Data?

    /// Everything already saved, loaded once in Add mode by
    /// `loadExistingItems()` so the form can point out other batches of the
    /// product being typed. Stays empty in Edit mode.
    private(set) var existingItems: [Item] = []

    /// Set by the coordinator; called once `save` succeeds.
    var onSaved: ((Item) -> Void)?
    /// Set by the coordinator to ask whether to add the new item to
    /// `existing` (see `ItemSaveDecision`). The coordinator answers with
    /// `mergePendingSave()`, `savePendingSeparately()` or
    /// `cancelPendingSave()`. Left nil, Save always creates a new batch.
    var onAskMerge: ((_ existing: Item, _ quantity: Double, _ unit: Item.Unit) -> Void)?
    /// The Save waiting on the merge question.
    private var pendingSave: (quantity: Double, existing: Item, saveSeparately: () -> Void)?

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
    /// Set by the coordinator to present the camera or photo library. The
    /// coordinator hands the result back through `setUserPhoto(_:)`.
    var onChoosePhoto: ((ItemPhotoSource) -> Void)?

    // Label scan (Add mode only; see `scanLabel(from:)`).

    /// Set by the coordinator to start a scan. It reads the label and hands
    /// the reading back through `readLabel(_:)`.
    var onScanLabel: ((LabelScanSource) -> Void)?
    /// Set by the coordinator before the form loads: true where the live
    /// camera scanner works, so Scan Label opens it straight away instead of
    /// offering Take Photo / Choose from Library.
    var offersLiveLabelScanner = false
    /// Set by the editor: the form's current values, which the fill rules
    /// compare against.
    var currentFormValues: (() -> ItemFormSnapshot?)?
    /// Set by the editor: put these values into the form.
    var onFormChanges: ((ItemFormChanges, FormChangeReason) -> Void)?

    @Published private(set) var scanState: LabelScanState = .idle
    /// The two dates to pick from when the label's day/month order is
    /// unclear; nil hides the chips.
    @Published private(set) var expiryChoice: ExpiryDateChoice?
    /// Fields whose value came from a scan and hasn't been edited since.
    /// A later scan may replace them; anything the user typed it may not.
    @Published private(set) var scannedFields: Set<ScanField> = []
    /// Fields the user has set themselves (typed, picked or stepped).
    private var userSetFields: Set<ScanField>
    /// What Undo puts back: the form's values from before the last scan
    /// for the fields it filled, and the scan marks from before it.
    private var undoRecord: (
        changes: ItemFormChanges, scannedFields: Set<ScanField>,
        expiryChoice: ExpiryDateChoice?, nameSource: LabelScanResult.NameSource?
    )?
    /// Where the scanned name in the form came from, so a later scan only
    /// replaces it with a better one. Meaningful while `scannedFields`
    /// holds `.name`.
    private var scannedNameSource: LabelScanResult.NameSource?
    private var scanTask: Task<Void, Never>?

    /// Remove Photo is only offered for the user's own photo; the automatic
    /// picture comes back on its own and can't be removed.
    var canRemovePhoto: Bool { userPhotoData != nil }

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
    var initialName: String { existingItem?.name ?? prefill?.name ?? "" }
    var initialCategory: String { existingItem?.category ?? prefill?.category ?? "" }
    var initialQuantity: Double { existingItem?.quantity ?? prefill?.quantity ?? 1 }
    var initialUnit: Item.Unit { existingItem?.unit ?? prefill?.unit ?? settings.defaultUnit }
    var initialPurchaseDate: Date { existingItem?.purchaseDate ?? Date() }
    var initialExpiryDate: Date { existingItem?.expiryDate ?? Date() }
    var initialNote: String { existingItem?.note ?? "" }
    var initialReminderDaysBefore: Int { existingItem?.reminderDaysBefore ?? settings.defaultReminderDaysBefore }

    /// New items can't be backdated into the past — existing (possibly
    /// already-expired) records keep whatever date they have and can be
    /// edited freely, per the spec: "New records cannot select past dates;
    /// existing expired records remain editable."
    var minimumExpiryDate: Date? {
        isEditing ? nil : Calendar.current.startOfDay(for: Date())
    }

    init(
        itemRepository: ItemRepository,
        productImageService: ProductImageServiceProtocol,
        existingItem: Item? = nil,
        prefill: ItemPrefill? = nil,
        settings: AppSettings = AppSettings(),
        catalog: @escaping () -> ProductCatalog = BundledProductImageService.loadBundledCatalog
    ) {
        self.settings = settings
        self.catalog = catalog
        // Edit mode shows the item as saved; a prefill only seeds Add.
        self.prefill = existingItem == nil ? prefill : nil
        self.itemRepository = itemRepository
        self.productImageService = productImageService
        self.existingItem = existingItem
        if let existingItem {
            self.userPhotoData = existingItem.hasUserPhoto ? existingItem.imageData : nil
        } else {
            self.userPhotoData = self.prefill?.userPhoto
        }
        // A prefilled amount (Buy Again, the shopping list) is the user's own: a scan keeps it.
        self.userSetFields = self.prefill == nil ? [] : [.size]
    }

    // MARK: Already opened

    /// What the "Already opened?" switch adds to a new item.
    struct OpenedInput: Equatable {
        var openedAt: Date
        var days: Int
    }

    /// Add mode only: an edited item is opened or undone from Details.
    var showsAlreadyOpenedOption: Bool { !isEditing }

    /// Starting value for "Use within N days" when the switch turns on.
    func suggestedOpenedDays(name: String, category: String) -> Int {
        openedShelfLife.suggestedDays(
            forName: name.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    // MARK: Existing batches

    /// Loads the saved items the batch hint compares against. Add mode
    /// only: an edited item is already one of the batches. A failed load
    /// isn't shown as an error: the hint is extra help, the form still
    /// saves, and Save reports any real storage problem.
    func loadExistingItems() async {
        guard !isEditing else { return }
        do {
            existingItems = try await itemRepository.fetchAll()
        } catch {
            existingItems = []
        }
    }

    /// A one-line note shown under Name while adding an item the user
    /// already has: "You have 2 Milk · next Dec 18", or "You already have
    /// Milk · expires Dec 18" for one batch. Nil in Edit mode, for a blank
    /// name, or when nothing matches. Matches by `ItemNameKey`, the same
    /// rule the Items list groups by.
    func batchHint(forName name: String, calendar: Calendar = .current, locale: Locale = .current) -> String? {
        guard !isEditing else { return nil }
        let batches = ItemGrouping.batches(named: name, in: existingItems)
        guard let soonest = batches.first else { return nil }
        let date = ItemsGroup.shortDate(soonest.effectiveExpiryDate(calendar: calendar), calendar: calendar, locale: locale)
        if batches.count == 1 {
            return "You already have \(soonest.name) · expires \(date)"
        }
        return "You have \(batches.count) \(soonest.name) · next \(date)"
    }

    // MARK: Photo

    func choosePhoto(from source: ItemPhotoSource) {
        onChoosePhoto?(source)
    }

    /// Uses `data` (already shrunk, see `ItemPhotoProcessor`) as the item's
    /// photo. Saved with the rest of the form; Cancel discards it.
    func setUserPhoto(_ data: Data) {
        userPhotoData = data
    }

    /// Drops the user's own photo so the automatic picture shows again.
    /// Saved with the rest of the form; Cancel keeps the original.
    func removeUserPhoto() {
        userPhotoData = nil
    }

    // MARK: Label scan

    /// Scan Label is for new items: an edited item already has its values.
    var showsLabelScan: Bool { !isEditing }

    /// Undo stays after a later scan that found nothing new: it still
    /// takes back the last fill.
    var canUndoScan: Bool {
        scanState != .reading && scanState != .idle && undoRecord != nil
    }

    /// The footer under Scan Label, or nil while there's nothing to say.
    func scanMessage(calendar: Calendar = .current, locale: Locale = .current) -> String? {
        scanState.message(calendar: calendar, locale: locale)
    }

    func scanLabel(from source: LabelScanSource) {
        onScanLabel?(source)
    }

    /// Runs `read` (the coordinator's call into the scan service) and fills
    /// the form from its reading. Starting another scan cancels this one; a
    /// photo that can't be read at all counts as nothing found.
    func readLabel(_ read: @escaping @MainActor () async throws -> LabelScanResult) {
        scanTask?.cancel()
        scanState = .reading
        scanTask = Task { [weak self] in
            let result: LabelScanResult
            do {
                result = try await read()
            } catch {
                result = .empty
            }
            guard !Task.isCancelled, let self else { return }
            applyScanResult(result)
        }
    }

    /// Stops a scan in progress, e.g. when the form closes.
    func cancelLabelScan() {
        scanTask?.cancel()
        scanTask = nil
        if scanState == .reading { scanState = .idle }
    }

    /// Which fields this reading would fill, by the fill rules: empty or
    /// default fields and ones an earlier scan filled; never what the user
    /// typed.
    func fillChanges(for result: LabelScanResult, current: ItemFormSnapshot, today: Date = Date(), calendar: Calendar = .current) -> ScanFill {
        var fillable = scannedFields
        if current.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { fillable.insert(.name) }
        if current.category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { fillable.insert(.category) }
        if !userSetFields.contains(.size) { fillable.insert(.size) }
        if !userSetFields.contains(.expiry) { fillable.insert(.expiry) }
        return LabelScanFiller.fill(
            for: result, current: current, fillable: fillable,
            scannedNameSource: scannedFields.contains(.name) ? scannedNameSource ?? .guess : nil,
            today: today, calendar: calendar
        )
    }

    /// Fills the form from a reading and sets the footer. Public for tests;
    /// the app goes through `readLabel(_:)`.
    func applyScanResult(_ result: LabelScanResult, today: Date = Date(), calendar: Calendar = .current) {
        guard let current = currentFormValues?() else { return }
        // A scan that changes nothing keeps Undo for the one before it.
        guard !result.isEmpty else {
            scanState = .nothingFound
            return
        }
        let fill = fillChanges(for: result, current: current, today: today, calendar: calendar)
        let filled = fill.changes.fields
        guard !filled.isEmpty else {
            scanState = fill.passedDate.map { .datePassed($0) } ?? .nothingNew
            return
        }
        undoRecord = (ItemFormChanges(restoring: filled, from: current), scannedFields, expiryChoice, scannedNameSource)
        if filled.contains(.name) { scannedNameSource = result.nameSource ?? .guess }
        scannedFields.formUnion(filled)
        if filled.contains(.expiry) { expiryChoice = fill.expiryChoice }
        onFormChanges?(fill.changes, .scan)
        scanState = .filled(filled, passedDate: fill.passedDate, passedReading: fill.passedReading)
    }

    /// Puts back the values from before the last scan, except any the user
    /// has edited since.
    func undoLastScan() {
        guard let record = undoRecord else { return }
        undoRecord = nil
        onFormChanges?(record.changes, .undo)
        scannedFields = record.scannedFields
        expiryChoice = record.expiryChoice
        scannedNameSource = record.nameSource
        scanState = .idle
    }

    /// The user changed `field` themselves: it's theirs now, so later scans
    /// and Undo leave it alone.
    func fieldEdited(_ field: ScanField) {
        userSetFields.insert(field)
        undoRecord?.changes.remove(field)
        if undoRecord?.changes.isEmpty == true { undoRecord = nil }
        if field == .expiry { expiryChoice = nil }
        // Last: the editor refreshes the scan footer (Undo) on this change.
        scannedFields.remove(field)
    }

    /// Picks one of the two readings of an unclear date.
    func chooseExpiry(_ date: Date) {
        guard var choice = expiryChoice, choice.options.contains(date) else { return }
        choice.selected = date
        expiryChoice = choice
        onFormChanges?(ItemFormChanges(expiryDate: date), .expiryChoice)
    }

    /// The automatic picture for an item called `name`: the catalog match,
    /// else the item's existing automatic picture if it keeps its name (a
    /// lookup miss never wipes it), else nil (the category icon). Used for
    /// the form's preview and on save, so both always agree.
    func automaticPhotoData(forName name: String) async -> Data? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let fetched = await productImageService.imageData(forProductNamed: trimmed) {
            return fetched
        }
        // A renamed item's old picture showed the old product: drop it.
        guard let existingItem, !existingItem.hasUserPhoto,
              existingItem.name.caseInsensitiveCompare(trimmed) == .orderedSame
        else { return nil }
        return existingItem.imageData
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

    // MARK: Merge

    /// `.askMerge` when, in Add mode, a saved item has the same
    /// `ItemNameKey`, the same expiry day and the same unit: two such
    /// batches would look identical in the list, so most likely it's more
    /// of the same purchase. Anything else (including an opened batch)
    /// differs enough to stay separate.
    func saveDecision(name: String, unit: Item.Unit, expiryDate: Date, calendar: Calendar = .current) -> ItemSaveDecision {
        guard !isEditing else { return .save }
        let match = ItemGrouping.batches(named: name, in: existingItems).first {
            // An opened batch runs on its own clock, so new sealed stock
            // never merges into it.
            !$0.isOpened && $0.unit == unit && calendar.isDate($0.expiryDate, inSameDayAs: expiryDate)
        }
        return match.map { .askMerge(existing: $0) } ?? .save
    }

    /// Save as the user tapped it: asks through `onAskMerge` first when
    /// `saveDecision` says so, otherwise saves straight away. Same inputs
    /// as `save`.
    func requestSave(
        name: String,
        category: String,
        quantity: Double,
        unit: Item.Unit,
        purchaseDate: Date,
        expiryDate: Date,
        note: String,
        reminderDaysBefore: Int,
        opened: OpenedInput? = nil
    ) {
        let saveSeparately: () -> Void = { [weak self] in
            guard let self else { return }
            save(
                name: name, category: category, quantity: quantity, unit: unit, purchaseDate: purchaseDate,
                expiryDate: expiryDate, note: note, reminderDaysBefore: reminderDaysBefore, opened: opened
            )
        }
        // An opened item runs on its own clock, so it never merges.
        guard opened == nil, let onAskMerge,
              case .askMerge(let existing) = saveDecision(name: name, unit: unit, expiryDate: expiryDate)
        else {
            saveSeparately()
            return
        }
        pendingSave = (quantity, existing, saveSeparately)
        onAskMerge(existing, quantity, unit)
    }

    /// Adds the pending quantity to the existing batch. Its note, photo,
    /// dates and reminder stay as they are, so its scheduled notification
    /// is still right and isn't touched.
    func mergePendingSave() {
        guard let pending = pendingSave else { return }
        pendingSave = nil
        var merged = pending.existing
        merged.quantity += pending.quantity
        merged.updatedAt = Date()

        errorMessage = nil
        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                try await itemRepository.save(merged)
                onSaved?(merged)
            } catch {
                errorMessage = "Couldn't add to \(merged.name): \(error.localizedDescription)"
            }
        }
    }

    /// Saves the pending item as its own batch after all.
    func savePendingSeparately() {
        guard let pending = pendingSave else { return }
        pendingSave = nil
        pending.saveSeparately()
    }

    /// Drops the pending Save; the form stays open as it was.
    func cancelPendingSave() {
        pendingSave = nil
    }

    // MARK: Save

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
        reminderDaysBefore: Int,
        opened: OpenedInput? = nil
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
            // Filled in below: the user's own photo, else the automatic one.
            imageData: userPhotoData,
            hasUserPhoto: userPhotoData != nil,
            // Edit keeps the opened state; changing the printed date only
            // moves the deadline if the printed date comes first. Add can
            // start opened ("Already opened?").
            openedAt: opened?.openedAt ?? existingItem?.openedAt,
            openedShelfLifeDays: opened.map { OpenedShelfLife.clamped($0.days) } ?? existingItem?.openedShelfLifeDays,
            createdAt: existingItem?.createdAt ?? Date(),
            updatedAt: Date()
        )

        Task {
            defer { isLoading = false }
            // The user's own photo always wins and is never looked up or
            // replaced. Otherwise use the automatic picture, which is never
            // an error: a miss just shows the category icon.
            if !item.hasUserPhoto {
                item.imageData = await automaticPhotoData(forName: item.name)
            }
            // The reminder follows from the save (see ReminderSyncService).
            // An edit also drops any "Remind Tomorrow" snooze.
            do {
                try await itemRepository.save(item)
                onSaved?(item)
            } catch {
                // ItemRepository's errors are whatever SwiftData/the fetch
                // layer throws (there's no ItemRepositoryError case
                // today) — surface localizedDescription rather
                // than silently failing, and leave a note for a future pass
                // to give this a friendlier, typed error surface.
                errorMessage = "Couldn't save this item: \(error.localizedDescription)"
            }
        }
    }
}
