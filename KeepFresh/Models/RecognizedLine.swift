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

    /// Lines as they're read on the label: top to bottom, and left to
    /// right within a row. Shared by the photo path and the live scanner,
    /// so "BEST BEFORE" over its date is linked either way.
    ///
    /// Lines join a row when their centre is within half a line of the
    /// row's top line; grouping first keeps the order consistent (a plain
    /// "nearly level" comparison isn't, with three lines at a slant).
    static func readingOrder(_ lines: [RecognizedLine]) -> [RecognizedLine] {
        // Vision's origin is bottom-left, so the top line has the largest y.
        let topFirst = lines.sorted { ($0.box.midY, -$0.box.minX) > ($1.box.midY, -$1.box.minX) }
        var rows: [[RecognizedLine]] = []
        for line in topFirst {
            if let anchor = rows.last?.first,
               abs(anchor.box.midY - line.box.midY) <= min(anchor.height, line.height) / 2 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.flatMap { row in row.sorted { $0.box.minX < $1.box.minX } }
    }
}
