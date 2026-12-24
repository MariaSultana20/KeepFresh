import Foundation

/// What the live label scanner has found so far, built up frame by frame.
///
/// Each update reads only the lines in view now, in reading order, so a
/// misread or the last product's text drops out as soon as it leaves the
/// frame. A value counts once two updates in a row agree on it, and then
/// stays after it leaves the frame: the user can point at the name, then
/// turn the pack to the date. Once a name is confirmed, only a stronger
/// one replaces it (see `LabelScanResult.NameSource`), so the back of the
/// pack can't rename the product; Start Over (`reset`) clears everything.
///
/// Pure: the reader is injected (the rules reader in the app, a stub in
/// tests).
struct LiveLabelReading {

    /// The lines in view at the last update, in reading order.
    private(set) var lines: [RecognizedLine] = []
    /// The lines that were in view when the name was confirmed: the front
    /// of the pack, for the language model to name the product from.
    private(set) var nameLines: [RecognizedLine] = []
    /// The values confirmed by two agreeing updates.
    private(set) var found = LabelScanResult.empty
    /// A name the user picked by tapping text; wins over the reader's.
    private(set) var chosenName: String?

    private var lastReading: LabelScanResult?

    private let read: ([RecognizedLine]) -> LabelScanResult

    init(read: @escaping ([RecognizedLine]) -> LabelScanResult) {
        self.read = read
    }

    /// Whether there's anything to fill the form with.
    var hasFindings: Bool {
        name != nil || found.size != nil || found.expiry != nil
    }

    /// The name to show: the tapped one, else the confirmed one.
    var name: String? { chosenName ?? found.name }

    /// Takes the lines the scanner sees now and reads them.
    mutating func update(_ visible: [RecognizedLine]) {
        lines = RecognizedLine.readingOrder(
            visible.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        )
        let reading = read(lines)
        defer { lastReading = reading }
        guard let lastReading else { return }

        if let name = reading.name, name == lastReading.name, name != found.name {
            let source = reading.nameSource ?? .guess
            if found.name == nil || source.outranks(found.nameSource ?? .guess) {
                found.name = name
                found.nameSource = source
                found.category = nil
                nameLines = lines
            }
        }
        // The category belongs with the name: only a reading of the named
        // product (or one before any name) sets it.
        if found.name == nil || reading.name == found.name {
            confirm(\.category, reading, lastReading)
        }
        confirm(\.size, reading, lastReading)
        confirm(\.expiry, reading, lastReading)
    }

    /// The user tapped this text: it's the product name.
    mutating func chooseName(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        chosenName = trimmed.isEmpty ? nil : trimmed
    }

    /// Start Over: forget everything found, to scan another product.
    mutating func reset() {
        self = LiveLabelReading(read: read)
    }

    /// What Done fills in, given the scan service's reading of
    /// `nameLines` (`full`, where the language model may name the product
    /// better). Its name is used only when its source outranks the card's,
    /// and a tapped name beats any reading. Size and date are exactly what
    /// the card showed, so the form gets what the user saw.
    func result(improvedBy full: LabelScanResult) -> LabelScanResult {
        if let chosenName {
            return LabelScanResult(
                name: chosenName, nameSource: .tapped, category: found.category ?? full.category,
                size: found.size, expiry: found.expiry
            )
        }
        let fullIsBetter = full.name != nil
            && (found.name == nil || (full.nameSource ?? .guess).outranks(found.nameSource ?? .guess))
        return LabelScanResult(
            name: fullIsBetter ? full.name : found.name,
            nameSource: fullIsBetter ? full.nameSource : found.nameSource,
            category: fullIsBetter ? full.category ?? found.category : found.category ?? full.category,
            size: found.size,
            expiry: found.expiry
        )
    }

    /// A field changes only when two updates in a row agree on a value; a
    /// field that drops out for a frame keeps what was confirmed.
    private mutating func confirm<Value: Equatable>(
        _ field: WritableKeyPath<LabelScanResult, Value?>,
        _ reading: LabelScanResult, _ previous: LabelScanResult
    ) {
        guard let value = reading[keyPath: field], value == previous[keyPath: field] else { return }
        found[keyPath: field] = value
    }
}
