import UIKit

/// Fake `LabelScanServiceProtocol` for view model tests and screenshot mode:
/// returns a set result (or error) and records what it was asked.
final class InMemoryLabelScanService: LabelScanServiceProtocol {

    var stubbedResult: LabelScanResult
    var stubbedError: Error?
    private(set) var scannedImageCount = 0
    private(set) var readLines: [[RecognizedLine]] = []
    private(set) var prewarmCount = 0

    init(result: LabelScanResult = .empty, error: Error? = nil) {
        self.stubbedResult = result
        self.stubbedError = error
    }

    func scan(_ image: UIImage) async throws -> LabelScanResult {
        scannedImageCount += 1
        if let stubbedError { throw stubbedError }
        return stubbedResult
    }

    func read(_ lines: [RecognizedLine]) async -> LabelScanResult {
        readLines.append(lines)
        return stubbedResult
    }

    func readRules(_ lines: [RecognizedLine]) -> LabelScanResult {
        stubbedResult
    }

    func prewarm() {
        prewarmCount += 1
    }
}
