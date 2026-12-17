import Foundation

/// Gathers the user's data and writes it to a file to hand to the share
/// sheet. Files go in their own folder under the temporary directory;
/// call `discard(_:)` once sharing is over so nothing lingers on disk.
@MainActor
struct DataExportService {

    private let itemRepository: ItemRepository
    private let eventRepository: ItemEventRepository
    private let settingsStore: SettingsStore
    private let now: () -> Date
    private let calendar: Calendar
    private let directory: URL

    init(
        itemRepository: ItemRepository,
        eventRepository: ItemEventRepository,
        settingsStore: SettingsStore,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current,
        directory: URL = FileManager.default.temporaryDirectory
    ) {
        self.itemRepository = itemRepository
        self.eventRepository = eventRepository
        self.settingsStore = settingsStore
        self.now = now
        self.calendar = calendar
        self.directory = directory
    }

    /// "KeepFresh Items 2026-12-17.csv".
    func exportItemsCSV() async throws -> URL {
        let items = try await itemRepository.fetchAll()
        let csv = exporter().itemsCSV(items)
        return try write(CSVExporter.fileData(csv), named: "KeepFresh Items \(stamp()).csv")
    }

    /// "KeepFresh History 2026-12-17.csv".
    func exportHistoryCSV() async throws -> URL {
        let events = try await eventRepository.allEvents()
        let csv = exporter().historyCSV(events)
        return try write(CSVExporter.fileData(csv), named: "KeepFresh History \(stamp()).csv")
    }

    /// Removes an exported file and the folder made for it.
    func discard(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    // MARK: Helpers

    private func exporter() -> CSVExporter {
        CSVExporter(
            referenceDate: now(),
            policy: ExpiryPolicy(expiringSoonDays: settingsStore.settings.expiringSoonDays),
            calendar: calendar
        )
    }

    func stamp() -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: now())
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Each export gets its own folder, so the file can keep a readable
    /// name without clashing with an earlier export of the same day.
    func write(_ data: Data, named name: String) throws -> URL {
        let folder = directory.appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }
}
