import XCTest
@testable import KeepFresh

@MainActor
final class DataExportServiceTests: XCTestCase {

    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("DataExportServiceTests-\(UUID())")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeService(items: [Item] = [], events: [ItemEvent] = [], shopping: [ShoppingListItem] = []) -> DataExportService {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return DataExportService(
            itemRepository: InMemoryItemRepository(seedItems: items),
            eventRepository: InMemoryItemEventRepository(seedEvents: events),
            shoppingListRepository: InMemoryShoppingListRepository(seedItems: shopping),
            settingsStore: InMemorySettingsStore(),
            appVersion: "9.9 (99)",
            now: { calendar.date(from: DateComponents(year: 2026, month: 12, day: 17))! },
            calendar: calendar,
            directory: directory
        )
    }

    func test_exportItemsCSV_writesANamedFileWithBOM() async throws {
        let service = makeService(items: [Item(name: "Milk", category: "Dairy", expiryDate: Date())])
        let url = try await service.exportItemsCSV()
        XCTAssertEqual(url.lastPathComponent, "KeepFresh Items 2026-12-17.csv")
        let data = try Data(contentsOf: url)
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("Milk,Dairy"))

        service.discard(url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
    }

    func test_exportBackup_roundTripsEverything() async throws {
        let item = Item(name: "Milk", category: "Dairy", expiryDate: Date(), imageData: Data([1]), hasUserPhoto: true)
        let event = ItemEvent(
            itemID: item.id, itemName: "Milk", category: "Dairy", quantity: 1, unit: .liter,
            kind: .used, date: Date(), statusAtEvent: .good, daysFromExpiry: 2
        )
        let line = ShoppingListItem(name: "Eggs")
        let service = makeService(items: [item], events: [event], shopping: [line])

        let backup = try await service.makeBackup()
        let url = try await service.exportBackup(backup, includingPhotos: true)
        XCTAssertEqual(url.lastPathComponent, "KeepFresh Backup 2026-12-17.keepfreshbackup")

        let decoded = try await BackupCoder.decode(Data(contentsOf: url))
        XCTAssertEqual(decoded.appVersion, "9.9 (99)")
        XCTAssertEqual(decoded.items.map(\.id), [item.id])
        XCTAssertEqual(decoded.items.first?.imageData, Data([1]))
        XCTAssertEqual(decoded.events.map(\.id), [event.id])
        XCTAssertEqual(decoded.shoppingList.map(\.id), [line.id])
    }

    func test_exportBackup_withoutPhotos_dropsThem() async throws {
        let item = Item(name: "Milk", category: "Dairy", expiryDate: Date(), imageData: Data([1]), hasUserPhoto: true)
        let service = makeService(items: [item])
        let url = try await service.exportBackup(try await service.makeBackup(), includingPhotos: false)
        let decoded = try await BackupCoder.decode(Data(contentsOf: url))
        XCTAssertNil(decoded.items.first?.imageData)
    }
}
