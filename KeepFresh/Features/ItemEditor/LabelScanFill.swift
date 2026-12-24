import Foundation

/// A part of the Add Item form a label scan can fill. Size covers the
/// quantity and its unit together ("500 g"): they're read as one.
enum ScanField: Int, Hashable, CaseIterable, Comparable {
    case name, category, size, expiry

    static func < (lhs: ScanField, rhs: ScanField) -> Bool { lhs.rawValue < rhs.rawValue }

    /// How the field is named in "Filled name and expiry date."
    var summaryName: String {
        switch self {
        case .name: "name"
        case .category: "category"
        case .size: "size"
        case .expiry: "expiry date"
        }
    }
}

/// The form's values when a scan comes back, as the editor holds them.
struct ItemFormSnapshot: Equatable {
    var name: String
    var category: String
    var quantityText: String
    var unit: Item.Unit
    var expiryDate: Date
}

/// Values to put into the form; nil leaves a field as it is. Used both to
/// fill the form from a scan and to put the old values back on Undo.
struct ItemFormChanges: Equatable {
    var name: String?
    var category: String?
    var quantityText: String?
    var unit: Item.Unit?
    var expiryDate: Date?

    var fields: Set<ScanField> {
        var fields: Set<ScanField> = []
        if name != nil { fields.insert(.name) }
        if category != nil { fields.insert(.category) }
        if quantityText != nil || unit != nil { fields.insert(.size) }
        if expiryDate != nil { fields.insert(.expiry) }
        return fields
    }

    var isEmpty: Bool { fields.isEmpty }

    /// The form's own values for `fields`, to restore them later.
    init(restoring fields: Set<ScanField>, from snapshot: ItemFormSnapshot) {
        if fields.contains(.name) { name = snapshot.name }
        if fields.contains(.category) { category = snapshot.category }
        if fields.contains(.size) {
            quantityText = snapshot.quantityText
            unit = snapshot.unit
        }
        if fields.contains(.expiry) { expiryDate = snapshot.expiryDate }
    }

    init(name: String? = nil, category: String? = nil, quantityText: String? = nil, unit: Item.Unit? = nil, expiryDate: Date? = nil) {
        self.name = name
        self.category = category
        self.quantityText = quantityText
        self.unit = unit
        self.expiryDate = expiryDate
    }

    /// Drops `field`, e.g. once the user has typed over it.
    mutating func remove(_ field: ScanField) {
        switch field {
        case .name: name = nil
        case .category: category = nil
        case .size:
            quantityText = nil
            unit = nil
        case .expiry: expiryDate = nil
        }
    }

    /// The quantity field's text: "2" rather than "2.0", "1.5" kept.
    static func quantityText(for value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
}

/// Two dates the label could mean: one date read two ways ("03/01/2027")
/// or two unlabelled dates. The form shows both; one tap switches.
struct ExpiryDateChoice: Equatable {
    /// The likelier one first.
    var options: [Date]
    var selected: Date
    var reason: ExpiryDateReading.Ambiguity = .order
}

/// What one scan does to the form.
struct ScanFill: Equatable {
    var changes = ItemFormChanges()
    /// Set when the date can be read two ways and both are still ahead.
    var expiryChoice: ExpiryDateChoice?
    /// The label's date, when it has already passed and so isn't filled
    /// (new items can't be backdated).
    var passedDate: Date?
    /// The other reading of a filled date, when that one has passed: the
    /// form says so, since the label may mean it.
    var passedReading: Date?
}

extension ExpiryDateReading {
    /// The readings that haven't passed, likeliest first: what a scan
    /// fills and offers.
    func readingsAhead(today: Date, calendar: Calendar) -> [Date] {
        let startOfToday = calendar.startOfDay(for: today)
        return ([date] + [alternative].compactMap { $0 }).filter { $0 >= startOfToday }
    }
}

/// The fill rules, kept pure so they're tested on their own: a scan only
/// fills a field the caller says may be filled (empty, a default, or from
/// an earlier scan), never one the user typed, and never with a past date.
/// A name from an earlier scan is only replaced by a stronger one (see
/// `LabelScanResult.NameSource`), and a filled-in category only along with
/// the name: the back of a pack doesn't get to rename the product.
enum LabelScanFiller {

    /// - Parameter scannedNameSource: where the form's name came from, when
    ///   an earlier scan filled it; nil when it's empty or the user's.
    static func fill(
        for result: LabelScanResult,
        current: ItemFormSnapshot,
        fillable: Set<ScanField>,
        scannedNameSource: LabelScanResult.NameSource? = nil,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> ScanFill {
        var fill = ScanFill()

        if fillable.contains(.name), let name = result.name, name != current.name,
           replacesName(scannedNameSource, with: result.nameSource ?? .guess) {
            fill.changes.name = name
        }
        let categoryIsEmpty = current.category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if fillable.contains(.category), let category = result.category, category != current.category,
           fill.changes.name != nil || categoryIsEmpty {
            fill.changes.category = category
        }
        if fillable.contains(.size), let size = result.size {
            let text = ItemFormChanges.quantityText(for: size.quantity)
            if text != current.quantityText || size.unit != current.unit {
                fill.changes.quantityText = text
                fill.changes.unit = size.unit
            }
        }
        if let expiry = result.expiry {
            let ahead = expiry.readingsAhead(today: today, calendar: calendar)
            if let first = ahead.first {
                if fillable.contains(.expiry) {
                    fill.changes.expiryDate = first
                    if ahead.count > 1 {
                        fill.expiryChoice = ExpiryDateChoice(options: ahead, selected: first, reason: expiry.ambiguity)
                    }
                    let readings = [expiry.date] + [expiry.alternative].compactMap { $0 }
                    fill.passedReading = readings.first { !ahead.contains($0) }
                }
            } else {
                fill.passedDate = expiry.date
            }
        }
        return fill
    }

    /// A tapped name always replaces; otherwise only a stronger source.
    static func replacesName(_ held: LabelScanResult.NameSource?, with incoming: LabelScanResult.NameSource) -> Bool {
        guard let held else { return true }
        return incoming == .tapped || incoming > held
    }
}

/// Where a label scan reads from.
enum LabelScanSource: Equatable {
    /// The live camera scanner (VisionKit), where the phone supports it.
    case liveCamera
    /// One photo taken with the camera.
    case camera
    /// A saved photo.
    case library
}

/// Why the editor is being asked to change form values.
enum FormChangeReason: Equatable {
    /// A scan filled them: tint the rows and confirm.
    case scan
    /// Undo put the old values back.
    case undo
    /// The user picked the other reading of an unclear date.
    case expiryChoice
}

/// The Scan Label footer's state.
enum LabelScanState: Equatable {
    case idle
    case reading
    /// `fields` were filled; `passedDate` is set when the label's date had
    /// passed and so wasn't; `passedReading` when the filled date read the
    /// other way round has passed.
    case filled(Set<ScanField>, passedDate: Date?, passedReading: Date? = nil)
    /// Only a past date was found.
    case datePassed(Date)
    /// The label had details, but every one was already in the form.
    case nothingNew
    case nothingFound

    func message(calendar: Calendar = .current, locale: Locale = .current) -> String? {
        switch self {
        case .idle, .reading:
            return nil
        case let .filled(fields, passedDate, passedReading):
            let names = fields.sorted().map(\.summaryName)
            var message = "Filled \(Self.list(names)). Check \(fields.count == 1 ? "it" : "them") before saving."
            if let passedDate {
                message += " " + Self.passedMessage(passedDate, calendar: calendar, locale: locale)
            }
            if let passedReading {
                let date = Self.format(passedReading, calendar: calendar, locale: locale)
                message += " Check the date: read the other way round it's \(date), which has passed."
            }
            return message
        case let .datePassed(date):
            return Self.passedMessage(date, calendar: calendar, locale: locale)
        case .nothingNew:
            return "Nothing new on this label. Your entries were kept."
        case .nothingFound:
            return "Couldn't read this label. Try closer, in good light, with the date in view."
        }
    }

    /// "name", "name and size", "name, size and expiry date".
    private static func list(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    private static func passedMessage(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        "This label's date has passed (\(format(date, calendar: calendar, locale: locale)))."
    }

    private static func format(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}
