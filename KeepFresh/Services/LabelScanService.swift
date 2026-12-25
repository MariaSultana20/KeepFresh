import os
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
    /// The rules alone, at once: what the live scanner shows as it goes.
    func readRules(_ lines: [RecognizedLine]) -> LabelScanResult
    /// Starts loading what a scan needs (the language model, where there
    /// is one) while the user is still pointing the camera.
    func prewarm()
}

/// Vision text recognition, then the rules reader, then (where the phone
/// has one) the on-device language model for a better name. Everything
/// on device.
final class LabelScanService: LabelScanServiceProtocol {

    /// How long a scan waits for the model before keeping the rules name.
    static let defaultModelTimeout: TimeInterval = 3

    private let recognizer: LabelTextRecognizing
    private let nameSuggester: LabelNameSuggesting?
    private let modelTimeout: TimeInterval
    private let loadCatalog: () -> ProductCatalog
    private lazy var catalog = loadCatalog()
    private let log = Logger(subsystem: "com.maria.keepfresh", category: "LabelScan")

    init(
        recognizer: LabelTextRecognizing = VisionLabelTextRecognizer(),
        nameSuggester: LabelNameSuggesting? = LabelNameSuggesters.onDevice(),
        modelTimeout: TimeInterval = LabelScanService.defaultModelTimeout,
        catalog: @escaping () -> ProductCatalog = BundledProductImageService.loadBundledCatalog
    ) {
        self.recognizer = recognizer
        self.nameSuggester = nameSuggester
        self.modelTimeout = modelTimeout
        self.loadCatalog = catalog
    }

    func scan(_ image: UIImage) async throws -> LabelScanResult {
        let lines = try await recognizer.recognizeLines(in: image)
        // Also loads the catalog before the two reads below share it.
        guard readRules(lines).expiry == nil else { return await read(lines) }
        // No date: often print too small for one read of the whole photo.
        // Read it closer, in parts, while the model names the product.
        async let closerExpiry = expiryInSmallPrint(of: image)
        var result = await read(lines)
        result.expiry = await closerExpiry
        return result
    }

    /// The date from the small-print read; nil if it finds none or fails.
    /// The first read already gave a result, so a failure here only means
    /// no date, like a label without one.
    private func expiryInSmallPrint(of image: UIImage) async -> ExpiryDateReading? {
        do {
            return readRules(try await recognizer.recognizeSmallPrint(in: image)).expiry
        } catch {
            log.error("Small-print read failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    func read(_ lines: [RecognizedLine]) async -> LabelScanResult {
        let rules = readRules(lines)
        guard let nameSuggester, !lines.isEmpty else { return rules }
        do {
            let suggestion = try await Self.withTimeout(modelTimeout) {
                try await nameSuggester.suggest(for: lines)
            }
            return LabelScanMerger.merge(rules: rules, suggestion: suggestion)
        } catch {
            // The model is an extra: a refusal, an unsupported language or
            // a slow answer leaves the rules reading, which is complete.
            log.info("Label name model skipped: \(String(describing: error), privacy: .public)")
            return rules
        }
    }

    func readRules(_ lines: [RecognizedLine]) -> LabelScanResult {
        // "Today" is when the scan happens, for the past-date check.
        RuleBasedLabelReader(catalog: catalog, referenceDate: Date()).read(lines)
    }

    func prewarm() {
        _ = catalog
        nameSuggester?.prewarm()
    }

    struct TimedOut: Error {}

    /// The operation's result, or `TimedOut` after `seconds`, whichever
    /// comes first. Unlike a task group this doesn't wait for a slow
    /// operation to notice it was cancelled.
    static func withTimeout<T: Sendable>(
        _ seconds: TimeInterval,
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let finished = OSAllocatedUnfairLock(initialState: false)
        var work: Task<Void, Never>?
        var timer: Task<Void, Never>?
        defer {
            work?.cancel()
            timer?.cancel()
        }
        return try await withCheckedThrowingContinuation { continuation in
            @Sendable func finish(_ result: Result<T, Error>) {
                let isFirst = finished.withLock { done -> Bool in
                    defer { done = true }
                    return !done
                }
                if isFirst { continuation.resume(with: result) }
            }
            work = Task {
                do { finish(.success(try await operation())) } catch { finish(.failure(error)) }
            }
            timer = Task {
                try? await Task.sleep(for: .seconds(seconds))
                finish(.failure(TimedOut()))
            }
        }
    }
}
