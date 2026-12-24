import Foundation

/// What the live label scanner has found so far, built up frame by frame.
///
/// The camera recognises a little more (or a little differently) on every
/// frame, so the scanner keeps every line it has seen, by the scanner's id
/// for it, and reads them all again on each update. Lines that leave the
/// frame are kept: the user can point at the name, then turn the pack to
/// the date. A value only counts once two updates in a row agree on it, so
/// a misread that flickers for one frame never shows up.
///
/// Pure: the reader is injected (the rules reader in the app, a stub in
/// tests).
struct LiveLabelReading {

    /// Every line seen so far, latest text for each id, in first-seen order.
    private(set) var lines: [RecognizedLine] = []
    /// The values confirmed by two agreeing updates.
    private(set) var found = LabelScanResult.empty
    /// A name the user picked by tapping text; wins over the reader's.
    private(set) var chosenName: String?

    private var order: [String] = []
    private var linesByID: [String: RecognizedLine] = [:]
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

    /// Takes the lines the scanner sees now (id → line) and reads again.
    mutating func update(_ visible: [(id: String, line: RecognizedLine)]) {
        for (id, line) in visible where !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if linesByID[id] == nil { order.append(id) }
            linesByID[id] = line
        }
        lines = order.compactMap { linesByID[$0] }

        let reading = read(lines)
        if let lastReading {
            if confirm(\.name, reading, lastReading) { found.nameSource = reading.nameSource }
            confirm(\.category, reading, lastReading)
            confirm(\.size, reading, lastReading)
            confirm(\.expiry, reading, lastReading)
        }
        lastReading = reading
    }

    /// The user tapped this text: it's the product name.
    mutating func chooseName(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        chosenName = trimmed.isEmpty ? nil : trimmed
    }

    /// What Done fills in, given the scan service's reading of all the
    /// lines (`full`, where the language model may name the product
    /// better). Size and date are exactly what the card showed, so the
    /// form gets what the user saw; a tapped name beats any reading.
    func result(improvedBy full: LabelScanResult) -> LabelScanResult {
        LabelScanResult(
            name: chosenName ?? full.name ?? found.name,
            nameSource: chosenName != nil ? .tapped : full.name != nil ? full.nameSource : found.nameSource,
            category: full.category ?? found.category,
            size: found.size,
            expiry: found.expiry
        )
    }

    /// A field changes only when two updates in a row agree on a value; a
    /// field that drops out for a frame keeps what was confirmed.
    @discardableResult
    private mutating func confirm<Value: Equatable>(
        _ field: WritableKeyPath<LabelScanResult, Value?>,
        _ reading: LabelScanResult, _ previous: LabelScanResult
    ) -> Bool {
        guard let value = reading[keyPath: field], value == previous[keyPath: field] else { return false }
        found[keyPath: field] = value
        return true
    }
}
