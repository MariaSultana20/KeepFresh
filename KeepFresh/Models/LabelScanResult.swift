import Foundation

/// What a label scan found. Every field is optional: a scan of the back
/// of a pack may only find the date, a scan of the front only the name.
/// The form fills what's here and leaves the rest as it is.
struct LabelScanResult: Equatable {
    var name: String?
    /// Where `name` came from; nil counts as a guess.
    var nameSource: NameSource?
    /// One of `CategoryIcon.presetCategories`, or nil.
    var category: String?
    var size: PackageSize?
    var expiry: ExpiryDateReading?

    init(
        name: String? = nil, nameSource: NameSource? = nil, category: String? = nil,
        size: PackageSize? = nil, expiry: ExpiryDateReading? = nil
    ) {
        self.name = name
        self.nameSource = nameSource
        self.category = category
        self.size = size
        self.expiry = expiry
    }

    /// How much a scanned name can be trusted, weakest first. A later scan
    /// replaces a scanned name only with a stronger one, so turning the
    /// pack over to read the date can't rename the product.
    enum NameSource: Int, Comparable {
        /// The biggest text that looked like a name.
        case guess
        /// A catalog product named by one word of a longer line, or by a
        /// line in smaller print ("Salsa" in "Salsa de Soja", "COCOA" under
        /// the brand on a chocolate bar). Often the wrong product, so the
        /// model's reading of the whole label beats it.
        case catalogWord
        /// The on-device language model's reading of the label.
        case model
        /// A catalog product that is the whole of one of the biggest
        /// lines ("Semi Skimmed Milk").
        case catalog
        /// Text the user tapped in the live scanner.
        case tapped

        static func < (lhs: NameSource, rhs: NameSource) -> Bool { lhs.rawValue < rhs.rawValue }

        /// Whether a name from this source should replace one from `held`:
        /// a tap always does, anything else only when it's stronger.
        func outranks(_ held: NameSource) -> Bool {
            self == .tapped || self > held
        }
    }

    static let empty = LabelScanResult()

    var isEmpty: Bool { name == nil && category == nil && size == nil && expiry == nil }
}
