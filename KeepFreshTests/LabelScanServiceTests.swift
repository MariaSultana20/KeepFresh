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

    private func service(_ recognizer: LabelTextRecognizing) -> LabelScanService {
        let catalog = catalog
        return LabelScanService(recognizer: recognizer, catalog: { catalog })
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
        XCTAssertEqual(VisionLabelTextRecognizer.readingOrder(lines).map(\.text), ["top left", "top right", "bottom"])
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
