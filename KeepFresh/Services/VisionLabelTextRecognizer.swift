import UIKit
import Vision

/// Turns a photo into lines of text. A seam so `LabelScanService` can be
/// tested with lines typed into the test instead of real photos.
protocol LabelTextRecognizing {
    func recognizeLines(in image: UIImage) async throws -> [RecognizedLine]
}

enum LabelTextRecognitionError: LocalizedError {
    case unreadableImage

    var errorDescription: String? {
        switch self {
        case .unreadableImage: return "This photo couldn't be opened."
        }
    }
}

/// On-device text recognition with Vision (`VNRecognizeTextRequest`, the
/// accurate model). Nothing leaves the phone.
struct VisionLabelTextRecognizer: LabelTextRecognizing {

    /// Language correction fixes misread words, which helps the catalog
    /// match the name; dates and sizes are digits, which it leaves alone.
    /// Re-check against real label photos when they're added as fixtures.
    var usesLanguageCorrection = true

    /// Label words Vision's dictionary may not know, so correction keeps them.
    static let labelWords = ["BBE", "EXP", "MFG", "MFD", "PKD", "LOT", "kcal", "kJ", "ml", "cl"]

    func recognizeLines(in image: UIImage) async throws -> [RecognizedLine] {
        guard let prepared = LabelImagePreparer.prepare(image) else {
            throw LabelTextRecognitionError.unreadableImage
        }
        let usesLanguageCorrection = usesLanguageCorrection
        // Vision's perform is synchronous and slow (~0.5–1 s): keep it off
        // the main thread.
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.automaticallyDetectsLanguage = true
                request.usesLanguageCorrection = usesLanguageCorrection
                request.customWords = Self.labelWords
                let handler = VNImageRequestHandler(cgImage: prepared.image, orientation: prepared.orientation)
                do {
                    try handler.perform([request])
                    let lines = (request.results ?? []).compactMap { observation -> RecognizedLine? in
                        guard let text = observation.topCandidates(1).first?.string else { return nil }
                        return RecognizedLine(text: text, box: observation.boundingBox)
                    }
                    continuation.resume(returning: Self.readingOrder(lines))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Top to bottom, then left to right (Vision's origin is bottom-left).
    static func readingOrder(_ lines: [RecognizedLine]) -> [RecognizedLine] {
        lines.sorted { a, b in
            if abs(a.box.midY - b.box.midY) > min(a.height, b.height) / 2 {
                return a.box.midY > b.box.midY
            }
            return a.box.minX < b.box.minX
        }
    }
}
