import XCTest
@testable import KeepFresh

/// The live scanner's running reading: lines kept across frames, values
/// confirmed only when two updates agree, a tapped name, and what Done fills.
final class LiveLabelReadingTests: XCTestCase {

    private let size = PackageSize(quantity: 500, unit: .gram)
    private let expiry = ExpiryDateReading(
        date: Date(timeIntervalSince1970: 1_800_000_000), alternative: nil, isPast: false
    )

    /// A reader that returns the next stubbed reading on each call and
    /// records the lines it got.
    private final class Reader {
        var readings: [LabelScanResult]
        private(set) var calls: [[String]] = []
        init(_ readings: [LabelScanResult]) { self.readings = readings }
        func read(_ lines: [RecognizedLine]) -> LabelScanResult {
            calls.append(lines.map(\.text))
            return readings.isEmpty ? .empty : readings.removeFirst()
        }
    }

    private func line(_ id: String, _ text: String) -> (id: String, line: RecognizedLine) {
        (id: id, line: RecognizedLine(text))
    }

    func test_aValueSeenOnceIsNotFound() {
        let reader = Reader([LabelScanResult(name: "Greek Yogurt", size: size)])
        var reading = LiveLabelReading(read: reader.read)

        reading.update([line("a", "Greek Yogurt")])

        XCTAssertNil(reading.name)
        XCTAssertNil(reading.found.size)
        XCTAssertFalse(reading.hasFindings)
    }

    func test_aValueSeenTwiceInARowIsFound() {
        let seen = LabelScanResult(name: "Greek Yogurt", size: size, expiry: expiry)
        let reader = Reader([seen, seen])
        var reading = LiveLabelReading(read: reader.read)

        reading.update([line("a", "Greek Yogurt")])
        reading.update([line("a", "Greek Yogurt")])

        XCTAssertEqual(reading.name, "Greek Yogurt")
        XCTAssertEqual(reading.found.size, size)
        XCTAssertEqual(reading.found.expiry, expiry)
        XCTAssertTrue(reading.hasFindings)
    }

    func test_aFlickeringMisreadIsNotFound() {
        let reader = Reader([
            LabelScanResult(size: PackageSize(quantity: 5, unit: .gram)),
            LabelScanResult(size: size),
            LabelScanResult(size: size),
        ])
        var reading = LiveLabelReading(read: reader.read)

        reading.update([line("a", "5 g")])
        reading.update([line("a", "500 g")])
        XCTAssertNil(reading.found.size, "two different readings don't agree")

        reading.update([line("a", "500 g")])
        XCTAssertEqual(reading.found.size, size)
    }

    func test_aFoundValueStaysWhenItDropsOutForAFrame() {
        let reader = Reader([LabelScanResult(size: size), LabelScanResult(size: size), .empty])
        var reading = LiveLabelReading(read: reader.read)

        reading.update([line("a", "500 g")])
        reading.update([line("a", "500 g")])
        reading.update([line("a", "500 g")])

        XCTAssertEqual(reading.found.size, size)
    }

    func test_linesThatLeaveTheFrameAreKept() {
        let reader = Reader([])
        var reading = LiveLabelReading(read: reader.read)

        reading.update([line("name", "Greek Yogurt")])
        reading.update([line("date", "BEST BEFORE 03/02/2027")])

        XCTAssertEqual(reading.lines.map(\.text), ["Greek Yogurt", "BEST BEFORE 03/02/2027"])
        XCTAssertEqual(reader.calls.last, ["Greek Yogurt", "BEST BEFORE 03/02/2027"])
    }

    func test_aLineReadAgainReplacesItsTextInPlace() {
        var reading = LiveLabelReading(read: Reader([]).read)

        reading.update([line("a", "Greek Yogurl"), line("b", "500 g")])
        reading.update([line("a", "Greek Yogurt")])

        XCTAssertEqual(reading.lines.map(\.text), ["Greek Yogurt", "500 g"])
    }

    func test_blankLinesAreIgnored() {
        var reading = LiveLabelReading(read: Reader([]).read)

        reading.update([line("a", "  "), line("b", "500 g")])

        XCTAssertEqual(reading.lines.map(\.text), ["500 g"])
    }

    func test_aTappedNameWinsAndCountsAsAFinding() {
        let seen = LabelScanResult(name: "Natural Full Fat")
        var reading = LiveLabelReading(read: Reader([seen, seen]).read)
        reading.update([line("a", "Natural Full Fat")])
        reading.update([line("a", "Natural Full Fat")])

        reading.chooseName("  Greek Yogurt ")

        XCTAssertEqual(reading.name, "Greek Yogurt")
        XCTAssertTrue(reading.hasFindings)
    }

    func test_tappingBlankTextClearsTheChosenName() {
        var reading = LiveLabelReading(read: Reader([]).read)
        reading.chooseName("Greek Yogurt")

        reading.chooseName(" ")

        XCTAssertNil(reading.name)
        XCTAssertFalse(reading.hasFindings)
    }

    // MARK: Done

    func test_doneTakesTheModelsNameAndCategoryButTheCardsSizeAndDate() {
        let seen = LabelScanResult(name: "Yogurt", category: "Dairy", size: size, expiry: expiry)
        var reading = LiveLabelReading(read: Reader([seen, seen]).read)
        reading.update([line("a", "Yogurt")])
        reading.update([line("a", "Yogurt")])

        let full = LabelScanResult(
            name: "Greek Yogurt", category: "Dairy",
            size: PackageSize(quantity: 1, unit: .kilogram), expiry: nil
        )
        let result = reading.result(improvedBy: full)

        XCTAssertEqual(result.name, "Greek Yogurt")
        XCTAssertEqual(result.category, "Dairy")
        XCTAssertEqual(result.size, size, "the card's size, not a value the user never saw")
        XCTAssertEqual(result.expiry, expiry)
    }

    func test_doneKeepsATappedNameOverTheModel() {
        var reading = LiveLabelReading(read: Reader([]).read)
        reading.chooseName("Skyr")

        let result = reading.result(improvedBy: LabelScanResult(name: "Greek Yogurt"))

        XCTAssertEqual(result.name, "Skyr")
    }

    func test_doneFallsBackToTheCardsValuesWhenTheFullReadHasNone() {
        let seen = LabelScanResult(name: "Yogurt", category: "Dairy")
        var reading = LiveLabelReading(read: Reader([seen, seen]).read)
        reading.update([line("a", "Yogurt")])
        reading.update([line("a", "Yogurt")])

        let result = reading.result(improvedBy: .empty)

        XCTAssertEqual(result.name, "Yogurt")
        XCTAssertEqual(result.category, "Dairy")
    }
}
