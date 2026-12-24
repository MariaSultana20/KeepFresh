import UIKit

/// Reads a package label into form values. Injected into the Item Editor
/// like the other seams, so view model tests use `InMemoryLabelScanService`.
protocol LabelScanServiceProtocol: AnyObject {
    /// Recognises the text in a photo and reads it. Throws only when the
    /// photo can't be read at all; a label with nothing useful on it gives
    /// an empty result.
    func scan(_ image: UIImage) async throws -> LabelScanResult
    /// Reads lines the live scanner already recognised.
    func read(_ lines: [RecognizedLine]) async -> LabelScanResult
    /// Starts loading what a scan needs (the language model, where there
    /// is one) while the user is still pointing the camera.
    func prewarm()
}

/// Vision text recognition, then the rules reader. Everything on device.
final class LabelScanService: LabelScanServiceProtocol {

    private let recognizer: LabelTextRecognizing
    private let loadCatalog: () -> ProductCatalog
    private lazy var catalog = loadCatalog()

    init(
        recognizer: LabelTextRecognizing = VisionLabelTextRecognizer(),
        catalog: @escaping () -> ProductCatalog = BundledProductImageService.loadBundledCatalog
    ) {
        self.recognizer = recognizer
        self.loadCatalog = catalog
    }

    func scan(_ image: UIImage) async throws -> LabelScanResult {
        let lines = try await recognizer.recognizeLines(in: image)
        return await read(lines)
    }

    func read(_ lines: [RecognizedLine]) async -> LabelScanResult {
        // "Today" is when the scan happens, for the past-date check.
        RuleBasedLabelReader(catalog: catalog, referenceDate: Date()).read(lines)
    }

    func prewarm() {
        _ = catalog
    }
}
