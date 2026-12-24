import Foundation

/// What a label scan found. Every field is optional: a scan of the back
/// of a pack may only find the date, a scan of the front only the name.
/// The form fills what's here and leaves the rest as it is.
struct LabelScanResult: Equatable {
    var name: String?
    /// One of `CategoryIcon.presetCategories`, or nil.
    var category: String?
    var size: PackageSize?
    var expiry: ExpiryDateReading?

    init(name: String? = nil, category: String? = nil, size: PackageSize? = nil, expiry: ExpiryDateReading? = nil) {
        self.name = name
        self.category = category
        self.size = size
        self.expiry = expiry
    }

    static let empty = LabelScanResult()

    var isEmpty: Bool { name == nil && category == nil && size == nil && expiry == nil }
}
