import XCTest
@testable import KeepFresh

final class BackupCoderTests: XCTestCase {

    private let exportedAt = Date(timeIntervalSince1970: 1_797_000_000.123)

    private func makeBackup(photo: Data? = Data([1, 2, 3, 4])) -> Backup {
        var settings = AppSettings()
        settings.expiringSoonDays = 5
        settings.defaultUnit = .gram
        let milk = Item(
            name: "Milk", category: "Dairy", quantity: 2, unit: .liter,
            expiryDate: Date(timeIntervalSince1970: 1_797_500_000), note: "Oat, \"barista\"",
            imageData: photo, hasUserPhoto: photo != nil,
            createdAt: Date(timeIntervalSince1970: 1_796_000_000.5), updatedAt: Date(timeIntervalSince1970: 1_796_100_000.25)
        )
        let catalogPicture = Item(
            name: "Rice", category: "Pantry", expiryDate: Date(timeIntervalSince1970: 1_800_000_000),
            imageData: Data([9, 9]), hasUserPhoto: false,
            createdAt: Date(timeIntervalSince1970: 1_796_000_000), updatedAt: Date(timeIntervalSince1970: 1_796_000_000)
        )
        let event = ItemEvent(
            itemID: milk.id, itemName: "Milk", category: "Dairy", quantity: 1, unit: .liter,
            kind: .used, date: Date(timeIntervalSince1970: 1_796_500_000), statusAtEvent: .good, daysFromExpiry: 4
        )
        let line = ShoppingListItem(name: "Eggs", quantity: 12, unit: .piece, createdAt: Date(timeIntervalSince1970: 1_796_600_000))
        return Backup(
            exportedAt: exportedAt, appVersion: "1.0 (1)",
            items: [milk, catalogPicture], events: [event], shoppingList: [line], settings: settings
        )
    }

    func test_roundTrip_keepsEverything() async throws {
        let backup = makeBackup()
        let decoded = try await BackupCoder.decode(BackupCoder.encode(backup))
        XCTAssertEqual(decoded, backup)
        XCTAssertEqual(decoded.format, 1)
    }

    func test_strippingPictures_withPhotos_keepsOnlyUserPhotos() async throws {
        let stripped = makeBackup().strippingPictures(keepingUserPhotos: true)
        let decoded = try await BackupCoder.decode(BackupCoder.encode(stripped))
        XCTAssertEqual(decoded.items[0].imageData, Data([1, 2, 3, 4]))
        XCTAssertTrue(decoded.items[0].hasUserPhoto)
        XCTAssertNil(decoded.items[1].imageData, "catalog pictures are looked up again on import")
    }

    func test_strippingPictures_withoutPhotos_dropsAllPictures() {
        let stripped = makeBackup().strippingPictures(keepingUserPhotos: false)
        XCTAssertTrue(stripped.items.allSatisfy { $0.imageData == nil && !$0.hasUserPhoto })
    }

    func test_photosAreBase64InTheJSON() async throws {
        let data = try await BackupCoder.encode(makeBackup())
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = json?["items"] as? [[String: Any]]
        XCTAssertEqual(items?.first?["imageData"] as? String, "AQIDBA==")
        XCTAssertEqual(json?["format"] as? Int, 1)
    }

    func test_userPhotoBytes_countsOnlyUserPhotos() {
        XCTAssertEqual(makeBackup(photo: Data(count: 300)).userPhotoBytes, 400)
        XCTAssertEqual(makeBackup(photo: nil).userPhotoBytes, 0)
    }

    func test_decode_newerFormat_isRefused() async throws {
        let encoded = try await BackupCoder.encode(makeBackup())
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        json["format"] = 2
        let data = try JSONSerialization.data(withJSONObject: json)
        await assertThrows(BackupError.newerFormat) { try await BackupCoder.decode(data) }
    }

    func test_decode_otherFiles_areNotBackups() async {
        await assertThrows(BackupError.notABackup) { try await BackupCoder.decode(Data("hello".utf8)) }
        await assertThrows(BackupError.notABackup) { try await BackupCoder.decode(Data("{\"name\":\"x\"}".utf8)) }
    }

    func test_decode_brokenBackup_isDamaged() async throws {
        let data = Data("{\"format\":1,\"items\":[{\"name\":\"Milk\"}]}".utf8)
        await assertThrows(BackupError.damaged) { try await BackupCoder.decode(data) }
        XCTAssertNotNil(BackupError.damaged.errorDescription)
    }

    private func assertThrows(
        _ expected: BackupError, _ body: () async throws -> Backup, line: UInt = #line
    ) async {
        do {
            _ = try await body()
            XCTFail("expected \(expected)", line: line)
        } catch {
            XCTAssertEqual(error as? BackupError, expected, line: line)
        }
    }
}
