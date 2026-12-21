import SwiftData
import XCTest
@testable import KeepFresh

final class StoreRecoveryServiceTests: XCTestCase {

    private var directory: URL!
    private var storeURL: URL { directory.appendingPathComponent("default.store") }
    private let fixedDate = Date(timeIntervalSince1970: 1_797_600_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("StoreRecoveryServiceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeService() -> StoreRecoveryService {
        StoreRecoveryService(storeURL: storeURL, now: { [fixedDate] in fixedDate })
    }

    private func write(_ name: String) throws {
        try Data("x".utf8).write(to: directory.appendingPathComponent(name))
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    func test_moveStoreAside_movesTheStoreItsLogsAndPhotos() throws {
        try write("default.store")
        try write("default.store-wal")
        try write("default.store-shm")
        let support = directory.appendingPathComponent(".default_SUPPORT/_EXTERNAL_DATA", isDirectory: true)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data("photo".utf8).write(to: support.appendingPathComponent("photo"))

        let folder = try makeService().moveStoreAside()

        for name in ["default.store", "default.store-wal", "default.store-shm", ".default_SUPPORT"] {
            XCTAssertFalse(exists(directory.appendingPathComponent(name)), "\(name) left behind")
            XCTAssertTrue(exists(folder.appendingPathComponent(name)), "\(name) not moved")
        }
        XCTAssertTrue(exists(folder.appendingPathComponent(".default_SUPPORT/_EXTERNAL_DATA/photo")))
        XCTAssertEqual(folder.deletingLastPathComponent().standardizedFileURL, directory.standardizedFileURL)
        XCTAssertTrue(folder.lastPathComponent.hasPrefix("Recovered-"))
        XCTAssertFalse(folder.lastPathComponent.contains(":"))
    }

    func test_moveStoreAside_whenLogFilesAreMissing_movesTheStore() throws {
        try write("default.store")

        let folder = try makeService().moveStoreAside()

        XCTAssertTrue(exists(folder.appendingPathComponent("default.store")))
    }

    func test_moveStoreAside_twiceAtTheSameTime_usesTwoFolders() throws {
        try write("default.store")
        let first = try makeService().moveStoreAside()
        try write("default.store")
        let second = try makeService().moveStoreAside()

        XCTAssertNotEqual(first, second)
        XCTAssertTrue(exists(first.appendingPathComponent("default.store")))
        XCTAssertTrue(exists(second.appendingPathComponent("default.store")))
    }

    /// The point of Start Fresh: a store SQLite can't read is moved away
    /// and the next open starts empty.
    @MainActor
    func test_damagedStore_failsToOpen_andOpensEmptyAfterBeingMovedAside() throws {
        try Data("not a database".utf8).write(to: storeURL)
        XCTAssertThrowsError(try PersistentStore.makeContainer(url: storeURL))

        try makeService().moveStoreAside()

        let container = try PersistentStore.makeContainer(url: storeURL)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<ItemEntity>()), 0)
    }
}
