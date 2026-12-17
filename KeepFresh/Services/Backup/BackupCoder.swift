import Foundation
import UniformTypeIdentifiers

/// Everything a user has in KeepFresh, as one file they can keep or move
/// to another phone (a `.keepfreshbackup`, which is JSON inside).
///
/// `format` says how the rest is laid out. Bump it only for a change an
/// older build can't read; adding an optional field doesn't need it.
struct Backup: Codable, Equatable {

    static let currentFormat = 1

    var format: Int
    var exportedAt: Date
    var appVersion: String
    var items: [Item]
    var events: [ItemEvent]
    var shoppingList: [ShoppingListItem]
    var settings: AppSettings

    init(
        exportedAt: Date,
        appVersion: String,
        items: [Item],
        events: [ItemEvent],
        shoppingList: [ShoppingListItem],
        settings: AppSettings
    ) {
        format = Self.currentFormat
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.items = items
        self.events = events
        self.shoppingList = shoppingList
        self.settings = settings
    }

    /// Catalog pictures are left out (the importing phone looks them up
    /// again from the item's name); the user's own photos stay only when
    /// `includingPhotos` is true. Photos are what makes a backup large.
    func strippingPictures(keepingUserPhotos includingPhotos: Bool) -> Backup {
        var copy = self
        copy.items = items.map { item in
            var item = item
            if !(includingPhotos && item.hasUserPhoto) {
                item.imageData = nil
                item.hasUserPhoto = false
            }
            return item
        }
        return copy
    }

    /// Bytes the user's own photos add to a backup: base64 grows data by a third.
    var userPhotoBytes: Int {
        items.filter(\.hasUserPhoto).reduce(0) { $0 + ($1.imageData?.count ?? 0) } * 4 / 3
    }
}

enum BackupError: LocalizedError, Equatable {
    /// Not JSON, or JSON without a format number.
    case notABackup
    /// Made by a later version of the app, in a layout this one can't read.
    case newerFormat
    /// Says it's a backup, but parts are missing or broken.
    case damaged

    var errorDescription: String? {
        switch self {
        case .notABackup: "This file isn't a KeepFresh backup."
        case .newerFormat: "This backup was made by a newer version of KeepFresh. Update the app, then try again."
        case .damaged: "This backup is damaged and can't be read."
        }
    }
}

/// Reads and writes backup files. Stateless; the work is plain JSON, so
/// both directions are `nonisolated` and run off the main actor — a backup
/// with photos can be tens of megabytes.
enum BackupCoder {

    static let fileExtension = "keepfreshbackup"
    static let typeIdentifier = "com.maria.keepfresh.backup"
    /// Declared in Info.plist (`UTExportedTypeDeclarations`), so Files and
    /// the document picker know a .keepfreshbackup belongs to KeepFresh.
    static var contentType: UTType { UTType(exportedAs: typeIdentifier, conformingTo: .json) }

    nonisolated static func encode(_ backup: Backup) async throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Self.timestamp().string(from: date))
        }
        return try encoder.encode(backup)
    }

    nonisolated static func decode(_ data: Data) async throws -> Backup {
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else {
            throw BackupError.notABackup
        }
        guard header.format <= Backup.currentFormat else { throw BackupError.newerFormat }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = Self.timestamp().date(from: text) ?? Self.timestamp(fractional: false).date(from: text) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(text)")
        }
        do {
            return try decoder.decode(Backup.self, from: data)
        } catch {
            throw BackupError.damaged
        }
    }

    /// Just enough to tell a backup from any other JSON, and which layout it uses.
    private struct Header: Decodable {
        let format: Int
    }

    /// ISO 8601 in UTC with milliseconds, so `updatedAt` survives the trip
    /// exactly enough for "newer wins" when merging.
    private static func timestamp(fractional: Bool = true) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = fractional ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return formatter
    }
}
