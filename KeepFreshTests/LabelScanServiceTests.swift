import UIKit
import XCTest
@testable import KeepFresh

final class LabelScanServiceTests: XCTestCase {

    private struct StubRecognizer: LabelTextRecognizing {
        var lines: [RecognizedLine] = []
        var error: Error?

        func recognizeLines(in image: UIImage) async throws -> [RecognizedLine] {
            if let error { throw error }
            return lines
        }
    }

    private let catalog = ProductCatalog(entries: [
        .init(id: "milk", name: "Milk", category: "Dairy", synonyms: ["whole milk"], image: nil),
    ])

    private final class StubSuggester: LabelNameSuggesting, @unchecked Sendable {
        var suggestion = LabelNameSuggestion()
        var error: Error?
        var delay: Duration = .zero
        var prewarmCount = 0
        var receivedLines: [RecognizedLine] = []

        func prewarm() { prewarmCount += 1 }

        func suggest(for lines: [RecognizedLine]) async throws -> LabelNameSuggestion {
            receivedLines = lines
            if delay > .zero { try await Task.sleep(for: delay) }
            if let error { throw error }
            return suggestion
        }
    }

    private struct ModelFailed: Error {}

    /// No model unless a test passes one: the Simulator may have the real
    /// one, which would make the rules tests depend on its answers.
    private func service(
        _ recognizer: LabelTextRecognizing,
        suggester: LabelNameSuggesting? = nil,
        timeout: TimeInterval = LabelScanService.defaultModelTimeout
    ) -> LabelScanService {
        let catalog = catalog
        return LabelScanService(recognizer: recognizer, nameSuggester: suggester, modelTimeout: timeout, catalog: { catalog })
    }

    private let frontOfPack = [
        RecognizedLine("FARMHOUSE", height: 0.12),
        RecognizedLine("Greek Style Yogurt", height: 0.08),
        RecognizedLine("500 g", height: 0.05),
    ]

    func test_model_namesProduct_sizeStillFromRules() async {
        let suggester = StubSuggester()
        suggester.suggestion = LabelNameSuggestion(name: "Greek Yogurt", category: "Dairy")
        let result = await service(StubRecognizer(), suggester: suggester).read(frontOfPack)
        XCTAssertEqual(result.name, "Greek Yogurt")
        XCTAssertEqual(result.category, "Dairy")
        XCTAssertEqual(result.size, PackageSize(quantity: 500, unit: .gram))
        XCTAssertEqual(suggester.receivedLines.map(\.text), frontOfPack.map(\.text))
    }

    func test_modelError_keepsRulesReading() async {
        let suggester = StubSuggester()
        suggester.error = ModelFailed()
        let withModel = await service(StubRecognizer(), suggester: suggester).read(frontOfPack)
        let rulesOnly = await service(StubRecognizer()).read(frontOfPack)
        XCTAssertEqual(withModel, rulesOnly)
        XCTAssertNotNil(rulesOnly.name)
    }

    func test_slowModel_timesOutToRulesReading() async {
        let suggester = StubSuggester()
        suggester.suggestion = LabelNameSuggestion(name: "Too Late", category: nil)
        suggester.delay = .seconds(5)
        let start = Date()
        let result = await service(StubRecognizer(), suggester: suggester, timeout: 0.1).read(frontOfPack)
        XCTAssertNotEqual(result.name, "Too Late")
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }

    func test_noLines_doesNotAskTheModel() async {
        let suggester = StubSuggester()
        let result = await service(StubRecognizer(), suggester: suggester).read([])
        XCTAssertTrue(result.isEmpty)
        XCTAssertTrue(suggester.receivedLines.isEmpty)
    }

    func test_prewarm_prewarmsTheModel() {
        let suggester = StubSuggester()
        service(StubRecognizer(), suggester: suggester).prewarm()
        XCTAssertEqual(suggester.prewarmCount, 1)
    }

    private static var nextYear: Int { Calendar.current.component(.year, from: Date()) + 1 }

    func test_scan_readsRecognisedLines() async throws {
        let recognizer = StubRecognizer(lines: [
            RecognizedLine("Whole Milk", height: 0.1),
            RecognizedLine("2 L", height: 0.05),
            RecognizedLine("USE BY 25/03/\(Self.nextYear)", height: 0.02),
        ])
        let result = try await service(recognizer).scan(UIImage())
        XCTAssertEqual(result.name, "Milk")
        XCTAssertEqual(result.category, "Dairy")
        XCTAssertEqual(result.size, PackageSize(quantity: 2, unit: .liter))
        XCTAssertEqual(result.expiry.map { Calendar.current.component(.month, from: $0.date) }, 3)
    }

    func test_scan_nothingReadable_isEmptyNotAnError() async throws {
        let result = try await service(StubRecognizer()).scan(UIImage())
        XCTAssertTrue(result.isEmpty)
    }

    func test_scan_recognizerError_isThrown() async {
        do {
            _ = try await service(StubRecognizer(error: LabelTextRecognitionError.unreadableImage)).scan(UIImage())
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? LabelTextRecognitionError, .unreadableImage)
        }
    }

    func test_readingOrder_topToBottomThenLeftToRight() {
        let lines = [
            RecognizedLine(text: "bottom", box: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.05)),
            RecognizedLine(text: "top right", box: CGRect(x: 0.6, y: 0.8, width: 0.3, height: 0.05)),
            RecognizedLine(text: "top left", box: CGRect(x: 0.1, y: 0.81, width: 0.3, height: 0.05)),
        ]
        XCTAssertEqual(RecognizedLine.readingOrder(lines).map(\.text), ["top left", "top right", "bottom"])
    }

    func test_readingOrder_slantedRow_staysOneRow() {
        // Three words on a slightly tilted line, given in a scrambled order.
        let lines = [
            RecognizedLine(text: "c", box: CGRect(x: 0.7, y: 0.48, width: 0.2, height: 0.06)),
            RecognizedLine(text: "a", box: CGRect(x: 0.1, y: 0.50, width: 0.2, height: 0.06)),
            RecognizedLine(text: "b", box: CGRect(x: 0.4, y: 0.49, width: 0.2, height: 0.06)),
            RecognizedLine(text: "below", box: CGRect(x: 0.0, y: 0.30, width: 0.2, height: 0.06)),
        ]
        XCTAssertEqual(RecognizedLine.readingOrder(lines).map(\.text), ["a", "b", "c", "below"])
        XCTAssertEqual(RecognizedLine.readingOrder(lines.reversed()).map(\.text), ["a", "b", "c", "below"])
    }

    func test_readingOrder_keywordAboveDate() {
        let lines = [
            RecognizedLine(text: "14/05/2027", box: CGRect(x: 0.2, y: 0.20, width: 0.3, height: 0.04)),
            RecognizedLine(text: "BEST BEFORE", box: CGRect(x: 0.2, y: 0.26, width: 0.3, height: 0.04)),
        ]
        XCTAssertEqual(RecognizedLine.readingOrder(lines).map(\.text), ["BEST BEFORE", "14/05/2027"])
    }

    /// The real Vision model on text drawn into an image: catches a broken
    /// request setup or orientation handling, which the stubs can't.
    func test_vision_readsPrintedText() async throws {
        let size = CGSize(width: 1200, height: 800)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let big: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 110), .foregroundColor: UIColor.black]
            let small: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 60), .foregroundColor: UIColor.black]
            ("Whole Milk" as NSString).draw(at: CGPoint(x: 60, y: 120), withAttributes: big)
            ("1 L" as NSString).draw(at: CGPoint(x: 60, y: 320), withAttributes: small)
            ("BEST BEFORE 14/05/\(Self.nextYear)" as NSString).draw(at: CGPoint(x: 60, y: 520), withAttributes: small)
        }
        let lines = try await VisionLabelTextRecognizer().recognizeLines(in: image)
        XCTAssertEqual(lines.first?.text, "Whole Milk", "\(lines.map(\.text))")

        let result = await service(StubRecognizer()).read(lines)
        XCTAssertEqual(result.name, "Milk")
        XCTAssertEqual(result.size, PackageSize(quantity: 1, unit: .liter))
        XCTAssertEqual(result.expiry.map { Calendar.current.component(.day, from: $0.date) }, 14)
    }
}
