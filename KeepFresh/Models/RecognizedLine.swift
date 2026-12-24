import CoreGraphics

/// One line of text recognised on a package label, by Vision on a photo
/// or by the live scanner. Only plain values, so the readers can be
/// tested with lines typed into a test.
struct RecognizedLine: Equatable, Sendable {
    var text: String
    /// The line's bounding box in normalised image coordinates (0…1,
    /// origin bottom-left, Vision's convention).
    var box: CGRect

    init(text: String, box: CGRect) {
        self.text = text
        self.box = box
    }

    /// A line at `height` (0…1 of the image) for tests and fakes.
    init(_ text: String, height: CGFloat = 0.03) {
        self.init(text: text, box: CGRect(x: 0, y: 0, width: 0.5, height: height))
    }

    /// How tall the text is. The product name is usually the biggest
    /// text on the front of the pack.
    var height: CGFloat { box.height }
}
