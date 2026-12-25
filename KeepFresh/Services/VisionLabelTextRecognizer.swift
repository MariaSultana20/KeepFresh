import UIKit
import Vision

/// Turns a photo into lines of text. A seam so `LabelScanService` can be
/// tested with lines typed into the test instead of real photos.
protocol LabelTextRecognizing {
    func recognizeLines(in image: UIImage) async throws -> [RecognizedLine]
    /// A slower, closer read for print too small for the first one: the
    /// photo in overlapping parts, each enlarged. Lines are in reading
    /// order with boxes in the whole photo; parts overlap, so a line can
    /// appear more than once.
    func recognizeSmallPrint(in image: UIImage) async throws -> [RecognizedLine]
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
        return try await Self.offMainThread {
            let lines = try Self.recognize(prepared.image, orientation: prepared.orientation,
                                           usesLanguageCorrection: usesLanguageCorrection)
            return RecognizedLine.readingOrder(lines)
        }
    }

    func recognizeSmallPrint(in image: UIImage) async throws -> [RecognizedLine] {
        guard let whole = LabelImagePreparer.prepareUpright(image) else {
            throw LabelTextRecognitionError.unreadableImage
        }
        let usesLanguageCorrection = usesLanguageCorrection
        // Five reads of about a second each.
        return try await Self.offMainThread {
            var lines: [RecognizedLine] = []
            for tile in LabelImagePreparer.tiles(of: whole) {
                for line in try Self.recognize(tile.image, orientation: .up,
                                               usesLanguageCorrection: usesLanguageCorrection) {
                    lines.append(RecognizedLine(text: line.text, box: tile.boxInWhole(line.box)))
                }
            }
            return RecognizedLine.readingOrder(lines)
        }
    }

    private static func recognize(
        _ image: CGImage, orientation: CGImagePropertyOrientation, usesLanguageCorrection: Bool
    ) throws -> [RecognizedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = usesLanguageCorrection
        request.customWords = labelWords
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return RecognizedLine(text: text, box: observation.boundingBox)
        }
    }

    private static func offMainThread<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try work() })
            }
        }
    }
}
