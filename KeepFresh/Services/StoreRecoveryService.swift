import Foundation

/// The file work behind the recovery screen shown when the store can't be
/// opened (see `StoreRecoveryCoordinator`).
///
/// "Start Fresh" never deletes the store: it moves the files into a dated
/// folder next to it, so a store that wouldn't open can still be looked at
/// or rescued by hand later.
struct StoreRecoveryService {

    /// The store file, e.g. `Application Support/default.store`.
    let storeURL: URL
    private let fileManager: FileManager
    private let now: () -> Date

    init(storeURL: URL, fileManager: FileManager = .default, now: @escaping () -> Date = Date.init) {
        self.storeURL = storeURL
        self.fileManager = fileManager
        self.now = now
    }

    /// Everything SwiftData keeps for one store: the SQLite file, its
    /// write-ahead log and shared-memory files, and the hidden folder that
    /// holds `.externalStorage` data (product photos).
    var storeFiles: [URL] {
        let directory = storeURL.deletingLastPathComponent()
        let name = storeURL.lastPathComponent
        let baseName = storeURL.deletingPathExtension().lastPathComponent
        return [
            storeURL,
            directory.appendingPathComponent(name + "-wal"),
            directory.appendingPathComponent(name + "-shm"),
            directory.appendingPathComponent(".\(baseName)_SUPPORT", isDirectory: true),
        ]
    }

    /// Moves every store file that exists into a new
    /// `Recovered-<date>` folder beside the store and returns that folder.
    /// The next open then starts with an empty store.
    @discardableResult
    func moveStoreAside() throws -> URL {
        let folder = try makeRecoveryFolder()
        for file in storeFiles where fileManager.fileExists(atPath: file.path) {
            try fileManager.moveItem(at: file, to: folder.appendingPathComponent(file.lastPathComponent))
        }
        return folder
    }

    /// `Recovered-2026-12-18T14-41-00Z`, with `-2`, `-3`, … added if a
    /// folder of that name is already there. Colons are left out because
    /// Files shows them as slashes.
    private func makeRecoveryFolder() throws -> URL {
        let stamp = ISO8601DateFormatter().string(from: now()).replacingOccurrences(of: ":", with: "-")
        let directory = storeURL.deletingLastPathComponent()
        var folder = directory.appendingPathComponent("Recovered-\(stamp)", isDirectory: true)
        var suffix = 2
        while fileManager.fileExists(atPath: folder.path) {
            folder = directory.appendingPathComponent("Recovered-\(stamp)-\(suffix)", isDirectory: true)
            suffix += 1
        }
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
