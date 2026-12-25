import XCTest
@testable import KeepFresh

/// The live scanner's running reading: only the lines in view are read,
/// values are confirmed when two updates agree and then kept, a confirmed
/// name is replaced only by a stronger one, a tapped name, Start Over, and
/// what Done fills.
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

    /// What the camera sees in one frame, top line first.
    private func frame(_ texts: String...) -> [RecognizedLine] {
        texts.enumerated().map { index, text in
            RecognizedLine(text: text, box: CGRect(x: 0.1, y: 0.9 - 0.1 * CGFloat(index), width: 0.5, height: 0.04))
        }
    }

    func test_aValueSeenOnceIsNotFound() {
        let reader = Reader([LabelScanResult(name: "Greek Yogurt", size: size)])
        var reading = LiveLabelReading(read: reader.read)

        reading.update(frame("Greek Yogurt"))

        XCTAssertNil(reading.name)
        XCTAssertNil(reading.found.size)
        XCTAssertFalse(reading.hasFindings)
    }

    func test_aValueSeenTwiceInARowIsFound() {
        let seen = LabelScanResult(name: "Greek Yogurt", size: size, expiry: expiry)
        let reader = Reader([seen, seen])
        var reading = LiveLabelReading(read: reader.read)

        reading.update(frame("Greek Yogurt"))
        reading.update(frame("Greek Yogurt"))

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

        reading.update(frame("5 g"))
        reading.update(frame("500 g"))
        XCTAssertNil(reading.found.size, "two different readings don't agree")

        reading.update(frame("500 g"))
        XCTAssertEqual(reading.found.size, size)
    }

    func test_aFoundValueStaysWhenItDropsOutForAFrame() {
        let reader = Reader([LabelScanResult(size: size), LabelScanResult(size: size), .empty])
        var reading = LiveLabelReading(read: reader.read)

        reading.update(frame("500 g"))
        reading.update(frame("500 g"))
        reading.update(frame("500 g"))

        XCTAssertEqual(reading.found.size, size)
    }

    func test_onlyTheLinesInViewAreRead() {
        let reader = Reader([])
        var reading = LiveLabelReading(read: reader.read)

        reading.update(frame("Greek Yogurt"))
        reading.update(frame("BEST BEFORE 03/02/2027"))

        XCTAssertEqual(reading.lines.map(\.text), ["BEST BEFORE 03/02/2027"])
        XCTAssertEqual(reader.calls.last, ["BEST BEFORE 03/02/2027"])
    }

    func test_linesAreReadInScreenOrder() {
        let reader = Reader([])
        var reading = LiveLabelReading(read: reader.read)
        let date = RecognizedLine(text: "03/02/2027", box: CGRect(x: 0.1, y: 0.4, width: 0.3, height: 0.04))
        let keyword = RecognizedLine(text: "BEST BEFORE", box: CGRect(x: 0.1, y: 0.5, width: 0.3, height: 0.04))

        reading.update([date, keyword])

        XCTAssertEqual(reader.calls.last, ["BEST BEFORE", "03/02/2027"])
    }

    func test_aMisreadSeenOnceThenOutOfView_isNeverFound() {
        let reader = Reader([
            LabelScanResult(size: PackageSize(quantity: 5, unit: .gram)),
            .empty,
            .empty,
        ])
        var reading = LiveLabelReading(read: reader.read)

        reading.update(frame("5 g"))
        reading.update(frame("Greek Yogurt"))
        reading.update(frame("Greek Yogurt"))

        XCTAssertNil(reading.found.size)
    }

    func test_aConfirmedDateOutOfView_isKept() {
        let dated = LabelScanResult(expiry: expiry)
        let reader = Reader([dated, dated, .empty, .empty])
        var reading = LiveLabelReading(read: reader.read)

        reading.update(frame("BEST BEFORE 03/02/2027"))
        reading.update(frame("BEST BEFORE 03/02/2027"))
        reading.update(frame("Greek Yogurt"))
        reading.update(frame("Greek Yogurt"))

        XCTAssertEqual(reading.found.expiry, expiry)
    }

    func test_frontThenBack_keepsTheFrontName() {
        let front = LabelScanResult(name: "Greek Yogurt", nameSource: .guess, category: "Dairy")
        let back = LabelScanResult(name: "Keep Refrigerated", nameSource: .guess, category: "Frozen", expiry: expiry)
        var reading = LiveLabelReading(read: Reader([front, front, back, back]).read)

        reading.update(frame("Greek Yogurt"))
        reading.update(frame("Greek Yogurt"))
        reading.update(frame("Keep Refrigerated", "BEST BEFORE 03/02/2027"))
        reading.update(frame("Keep Refrigerated", "BEST BEFORE 03/02/2027"))

        XCTAssertEqual(reading.name, "Greek Yogurt")
        XCTAssertEqual(reading.found.category, "Dairy")
        XCTAssertEqual(reading.found.expiry, expiry)
        XCTAssertEqual(reading.nameLines.map(\.text), ["Greek Yogurt"])
    }

    func test_aCatalogMatch_replacesAGuessedName() {
        let guess = LabelScanResult(name: "Cravendale", nameSource: .guess)
        let match = LabelScanResult(name: "Milk", nameSource: .catalog, category: "Dairy")
        var reading = LiveLabelReading(read: Reader([guess, guess, match, match]).read)

        reading.update(frame("Cravendale"))
        reading.update(frame("Cravendale"))
        reading.update(frame("Cravendale", "Semi Skimmed Milk"))
        reading.update(frame("Cravendale", "Semi Skimmed Milk"))

        XCTAssertEqual(reading.name, "Milk")
        XCTAssertEqual(reading.found.nameSource, .catalog)
        XCTAssertEqual(reading.found.category, "Dairy")
        XCTAssertEqual(reading.nameLines.map(\.text), ["Cravendale", "Semi Skimmed Milk"])
    }

    func test_startOver_clearsEverything() {
        let seen = LabelScanResult(name: "Greek Yogurt", size: size, expiry: expiry)
        let other = LabelScanResult(name: "Oat Milk", nameSource: .guess)
        var reading = LiveLabelReading(read: Reader([seen, seen, other, other]).read)
        reading.update(frame("Greek Yogurt"))
        reading.update(frame("Greek Yogurt"))
        reading.chooseName("Skyr")

        reading.reset()

        XCTAssertFalse(reading.hasFindings)
        XCTAssertNil(reading.chosenName)
        XCTAssertTrue(reading.nameLines.isEmpty)
        XCTAssertTrue(reading.lines.isEmpty)

        // The next product's name is taken, not held back by the last one.
        reading.update(frame("Oat Milk"))
        reading.update(frame("Oat Milk"))
        XCTAssertEqual(reading.name, "Oat Milk")
    }

    func test_blankLinesAreIgnored() {
        var reading = LiveLabelReading(read: Reader([]).read)

        reading.update(frame("  ", "500 g"))

        XCTAssertEqual(reading.lines.map(\.text), ["500 g"])
    }

    func test_aTappedNameWinsAndCountsAsAFinding() {
        let seen = LabelScanResult(name: "Natural Full Fat")
        var reading = LiveLabelReading(read: Reader([seen, seen]).read)
        reading.update(frame("Natural Full Fat"))
        reading.update(frame("Natural Full Fat"))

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
        let seen = LabelScanResult(name: "Yogurt", nameSource: .guess, category: "Dairy", size: size, expiry: expiry)
        var reading = LiveLabelReading(read: Reader([seen, seen]).read)
        reading.update(frame("Yogurt"))
        reading.update(frame("Yogurt"))

        let full = LabelScanResult(
            name: "Greek Yogurt", nameSource: .model, category: "Dairy",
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

        let result = reading.result(improvedBy: LabelScanResult(name: "Greek Yogurt", nameSource: .catalog))

        XCTAssertEqual(result.name, "Skyr")
        XCTAssertEqual(result.nameSource, .tapped)
    }

    func test_doneKeepsTheCardsCatalogNameOverTheModel() {
        let seen = LabelScanResult(name: "Milk", nameSource: .catalog, category: "Dairy")
        var reading = LiveLabelReading(read: Reader([seen, seen]).read)
        reading.update(frame("Semi Skimmed Milk"))
        reading.update(frame("Semi Skimmed Milk"))

        let result = reading.result(improvedBy: LabelScanResult(name: "Oat Drink", nameSource: .model, category: "Drinks"))

        XCTAssertEqual(result.name, "Milk")
        XCTAssertEqual(result.nameSource, .catalog)
        XCTAssertEqual(result.category, "Dairy")
    }

    func test_doneFallsBackToTheCardsValuesWhenTheFullReadHasNone() {
        let seen = LabelScanResult(name: "Yogurt", category: "Dairy")
        var reading = LiveLabelReading(read: Reader([seen, seen]).read)
        reading.update(frame("Yogurt"))
        reading.update(frame("Yogurt"))

        let result = reading.result(improvedBy: .empty)

        XCTAssertEqual(result.name, "Yogurt")
        XCTAssertEqual(result.category, "Dairy")
    }
}
