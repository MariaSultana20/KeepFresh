import Foundation

/// A tracked packaged product — the domain-layer value type used throughout
/// the UI and ViewModels. Deliberately a plain struct, not a SwiftData
/// `@Model`: persistence (added in a later commit, via `ItemRepository`)
/// maps this to/from its own on-disk `ItemEntity` representation, so no
/// screen or test ever has to depend on SwiftData directly.
///
/// Field set matches the Build Plan's confirmed addition of `quantity`,
/// `unit`, and `purchaseDate` on top of the original data-model spec.
struct Item: Identifiable, Equatable, Codable {

    /// Measurement unit for `quantity`. A closed set (picker in the Item
    /// Editor) rather than free text, so status/search/sort logic never has
    /// to parse unit strings.
    enum Unit: String, Codable, CaseIterable, Identifiable {
        case piece = "pcs"
        case gram = "g"
        case kilogram = "kg"
        case milliliter = "mL"
        case liter = "L"
        case pack = "pack"
        case box = "box"

        var id: String { rawValue }
        var displayName: String { rawValue }

        /// Counted things (pieces, packs, boxes) rather than a weight or
        /// volume. Only these can be used one at a time or split.
        var isCounted: Bool {
            switch self {
            case .piece, .pack, .box: return true
            case .gram, .kilogram, .milliliter, .liter: return false
            }
        }
    }

    var id: UUID
    var name: String
    var category: String
    var quantity: Double
    var unit: Unit
    var purchaseDate: Date?
    var expiryDate: Date
    var note: String?
    var reminderDaysBefore: Int
    var notificationIdentifiers: [String]
    /// Optional product picture bytes (PNG), resolved from the item's name
    /// against the bundled product catalog when the item is saved (see
    /// `BundledProductImageService`). Nil when the name matches no catalog
    /// product — the UI then shows the category icon (see `CategoryIcon`). Persisted off the
    /// main SwiftData store file via `.externalStorage` on `ItemEntity`.
    var imageData: Data?
    /// True when `imageData` is a photo the user took or picked themselves,
    /// rather than the automatic catalog picture. A user photo always wins:
    /// saving never replaces it with the catalog match. Removing it clears
    /// this flag and the automatic picture is looked up again.
    var hasUserPhoto: Bool
    /// When the user opened this item, or nil while it's still sealed.
    /// `expiryDate` always stays the date printed on the pack; an opened
    /// item's real deadline is `effectiveExpiryDate`.
    var openedAt: Date?
    /// How many days the item keeps once opened ("use within 5 days of
    /// opening"). Only meaningful together with `openedAt`.
    var openedShelfLifeDays: Int?
    /// Set by a reminder's "Remind Tomorrow" action: remind again at this
    /// moment. Ignored once it has passed.
    var reminderSnoozedUntil: Date?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        category: String,
        quantity: Double = 1,
        unit: Unit = .piece,
        purchaseDate: Date? = nil,
        expiryDate: Date,
        note: String? = nil,
        reminderDaysBefore: Int = 7,
        notificationIdentifiers: [String] = [],
        imageData: Data? = nil,
        hasUserPhoto: Bool = false,
        openedAt: Date? = nil,
        openedShelfLifeDays: Int? = nil,
        reminderSnoozedUntil: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.quantity = quantity
        self.unit = unit
        self.purchaseDate = purchaseDate
        self.expiryDate = expiryDate
        self.note = note
        self.reminderDaysBefore = reminderDaysBefore
        self.notificationIdentifiers = notificationIdentifiers
        self.imageData = imageData
        self.hasUserPhoto = hasUserPhoto
        self.openedAt = openedAt
        self.openedShelfLifeDays = openedShelfLifeDays
        self.reminderSnoozedUntil = reminderSnoozedUntil
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private static let quantityFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    /// Quantity formatted for display: whole numbers show no decimals, and
    /// fractional values up to two places, locale-aware. One definition so
    /// the row and Item Details can't disagree on how a quantity reads.
    /// Opening one of several sealed counted units ("1 of 6 yogurts")
    /// splits it into its own batch; a weight or volume never splits.
    var canSplitOnOpening: Bool {
        unit.isCounted && quantity >= 2 && !isOpened
    }

    var formattedQuantity: String {
        Item.formatQuantity(quantity)
    }

    static func formatQuantity(_ value: Double) -> String {
        quantityFormatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    var isOpened: Bool { openedAt != nil && openedShelfLifeDays != nil }

    /// The date this item must be used by: the printed `expiryDate`, or
    /// earlier once opened (see `ExpiryStatusCalculator.effectiveExpiry`).
    /// Status, sorting, filters, stats, grouping and reminders all go by
    /// this date; `expiryDate` is only shown as "Printed date".
    func effectiveExpiryDate(calendar: Calendar = .current) -> Date {
        ExpiryStatusCalculator.effectiveExpiry(
            printed: expiryDate, openedAt: openedAt, shelfLifeDays: openedShelfLifeDays, calendar: calendar
        )
    }

    var effectiveExpiryDate: Date { effectiveExpiryDate() }

    /// True when the opened deadline, not the printed date, is what counts.
    func isLimitedByOpening(calendar: Calendar = .current) -> Bool {
        isOpened && effectiveExpiryDate(calendar: calendar) < calendar.startOfDay(for: expiryDate)
    }

    /// Convenience wrapper around `ExpiryStatusCalculator` — the calculator
    /// itself stays a free function (easier to unit test in isolation);
    /// this just saves call sites from importing/naming it separately.
    func status(
        referenceDate: Date = Date(),
        policy: ExpiryPolicy = .default,
        calendar: Calendar = .current,
        timeZone: TimeZone = .current
    ) -> ExpiryStatus {
        ExpiryStatusCalculator.status(
            for: effectiveExpiryDate(calendar: calendar), referenceDate: referenceDate, policy: policy, calendar: calendar, timeZone: timeZone
        )
    }
}
